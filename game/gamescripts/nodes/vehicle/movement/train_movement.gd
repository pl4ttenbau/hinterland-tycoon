@icon("res://assets/icons/nodes_3d/icon_locomotive.svg")
class_name TrainMovement extends Node

signal started()
signal stopped()
signal reversing()
signal active_path_end_reached(reached_node: RailNodeData)

## Assigned by the train scene at instantiation, independently of this node's parent.
@export var train: Train3D
## Driver requests and the speed shown in the UI, as fractions of the consist's maximum speed.
var speed: VehicleSpeed = VehicleSpeed.new()
## Physical speed along the route in metres per second; `speed.current` mirrors it as a fraction.
var speed_mps: float = 0.0
## The route keeps its own geometry, fork subscriptions and debug markers.
var active_path: ActiveRailVehiclePath
## Distance along the assembled route to the first vehicle's centre.
@export var m_passed_since_start: float = 0.0
## Distance travelled within the segment currently under the first vehicle.
@export var m_passed_on_segment: float = 0.0
## Carriages keep their facing and order when travelling backwards.
@export var is_reversed: bool = false
## Derailment prevents restart until a future recovery action resets this flag.
@export var derailed: bool = false
## Parking node used to build the initial route before simulation starts.
@export var last_node: RailNodeData
## The first vehicle's segment is independent of provisional segments ahead.
@export var current_segment: VehiclePathSegment
## Direction of travel through the current track's node order.
@export var direction: Enums.PathDirection
## Starting is explicit; wiring dependencies never starts the train.
@export var is_started: bool = false
## Engine timestamp of the last explicit start, or -1 while stopped.
var running_msec: int = -1
## Distinguish this controller's own speed updates from external corrections.
var _writing_speed: bool = false
var _rollout_end_distance: float = INF
## Where automatic driving wants the train to stand (a tram at a stop), or null. The leading vehicle's
## centre comes to a stand there, braking on the normal service curve as for a red signal (see
## get_stop_authority()). Manual driving never sets it.
var stop_target: TrackStopPoint = null
## Share of full power the driver currently applies (0..1). Rises over NOTCH_UP_SECONDS while driving,
## drops to zero when braking or stopping. Makes starts gradual instead of an instant leap to full force.
var _throttle: float = 0.0
## How far the brakes are applied (0..1). Builds up over TrainDynamics.BRAKE_BUILD_UP_SECONDS while
## braking and falls over BRAKE_RELEASE_SECONDS afterwards; power only returns once it reaches zero.
var _brake_level: float = 0.0

## How far before and behind its middle a vehicle rests on the track, as a share of its length. An estimate that fits
## bogies as well as two axles. Later, markers in the vehicle models could give the real places.
const BOGIE_REACH: float = 0.35

## Time to open the throttle from idle to full power. Real drivers notch up over several seconds to avoid
## wheel slip and coupling snatch; this is a large part of why trains feel heavy when starting.
const NOTCH_UP_SECONDS: float = 8.0
## A stop target counts as reached within this distance of the leading vehicle's centre.
const STOP_REACHED_METRES: float = 0.5
## Time for released brakes to stop dragging. Vacuum and air brakes refill and lift the blocks slowly.
const BRAKE_RELEASE_SECONDS: float = 2.0
## Most acceleration the driver asks traction for. Physics says what a locomotive *can* do: a light
## Saxon IV K manages 1.1 m/s² at full regulator and cutoff, right at the slipping limit. Drivers never
## run like that; passenger trains are driven at about 0.3–0.5 m/s². This is the gentle end of it (0.2 until
## 2026-12-25, which felt slow on level track). Heavy trains stay below it anyway: their pull runs out first.
const DRIVER_MAX_ACCELERATION: float = 0.3
## A train too heavy for a hill still creeps up at this speed (5 km/h), so it never gets stuck and blocks the line.
## Not physics but a game rule: think of the driver sanding the rails.
const HILL_CRAWL_MPS: float = 5.0 / GameConstants.KMH_PER_MPS
## How quickly a train that can't start on a hill gets to HILL_CRAWL_MPS, in m/s².
const HILL_CRAWL_ACCELERATION: float = 0.05

## Elapsed engine time since start, preserving the former motor API.
var running_time: int:
	get(): return Time.get_ticks_msec() - self.running_msec if self.is_started else -1

## Wire references and signals before entering the tree.
func configure(owner_train: Train3D) -> void:
	self.train = owner_train
	## Move before model effects sample world displacement, preserving the previous parent-first order.
	self.process_physics_priority = self.train.process_physics_priority - 1
	if not self.speed.changed.is_connected(self._on_current_speed_changed):
		self.speed.changed.connect(self._on_current_speed_changed)
		self.active_path_end_reached.connect(self._on_active_path_end_reached)
	if not SignalBus.scene_root_ready.is_connected(self._on_world_ready):
		SignalBus.scene_root_ready.connect(self._on_world_ready)

## Placement needs world transforms, but all dependency wiring has already happened.
func _ready() -> void:
	self.place_vehicles()

## Configure the route and parking position before the train is inserted into the scene.
func init_segment_path() -> void:
	self.current_segment = VehiclePathSegmentBuilder.get_first_segment(self)
	self.active_path = ActiveRailVehiclePath.of_segment(self, self.current_segment)
	self.active_path.name = "SegmentPath"
	self.train.add_child(self.active_path)
	self.m_passed_since_start = self.active_path.curve.get_closest_offset(self.last_node.position)
	self.active_path.ensure_lookahead(self.get_front_distance())
	self.update_segment_progress()
	if self.train.is_inside_tree():
		self.place_vehicles()

## Starting preserves the selected target speed and any applied service brake.
func start() -> bool:
	if self.derailed or not is_instance_valid(self.train):
		return false
	self.is_started = true
	self.running_msec = Time.get_ticks_msec()
	self.started.emit()
	return true

## Limit the automatic depot departure to a distance along the active path.
func start_rollout(distance: float) -> void:
	self._rollout_end_distance = self.m_passed_since_start + distance
	if not self.start():
		self._rollout_end_distance = INF

func cancel_rollout() -> void:
	if is_finite(_rollout_end_distance):
		_rollout_end_distance = INF
		speed.target = 0.0

## Stopping switches the controller off and zeroes the speed immediately.
func stop() -> void:
	self._rollout_end_distance = INF
	self.is_started = false
	self._throttle = 0.0
	self._brake_level = 0.0
	self.running_msec = -1
	self._set_speed_mps(0.0)
	self.stopped.emit()

#region Speed
## Consist limits are read on demand, so coupling, splitting and loading need no notification.
func get_dynamics() -> TrainDynamics:
	if not is_instance_valid(self.train):
		return TrainDynamics.new()
	var dynamics: TrainDynamics = TrainDynamics.of_vehicles(self.train.vehicles)
	dynamics.add_load(self.train.load_kg())
	return dynamics

func get_max_speed_mps() -> float:
	return self.get_dynamics().max_speed_mps

func get_speed_mps() -> float:
	return self.speed_mps

## Applied traction control for effects; engine load is independent of wheel speed.
func get_traction_load() -> float:
	return clampf(_throttle, 0.0, 1.0) if is_started and not derailed else 0.0

## Map distance needed to stop from the current speed with service braking.
func get_stopping_distance() -> float:
	return self.get_dynamics().stopping_distance(self.speed_mps) * GameConstants.MAP_DISTANCE_SCALE

## Distance the train may still travel before it must stand: the rollout limit, the end of the known route,
## the stopping point before the first signal ahead that shows stop, or the stop target.
func get_movement_authority() -> float:
	var remaining: float = self._rollout_end_distance - self.m_passed_since_start
	var path: ActiveRailVehiclePath = self.get_active_path()
	if path != null:
		remaining = minf(remaining, path.curve.get_baked_length() - self.get_front_distance())
	remaining = minf(remaining, self.get_signal_authority())
	remaining = minf(remaining, self.get_stop_authority())
	return maxf(remaining, 0.0)

#region Stop target (automatic driving)
## Stand with the leading vehicle's centre at `point`, as soon as the route reaches it. The point must
## lie on the way ahead, so the switches on the way must already be set (RailRoutePath.apply_switches()).
func set_stop_target(point: TrackStopPoint) -> void:
	self.stop_target = point

func clear_stop_target() -> void:
	self.stop_target = null

## Metres from the leading vehicle's centre to the stop target, or INF while the target is not on the
## route known so far (the route ahead is only built as far as needed to stop; the target counts once
## the route reaches it). Negative when the train has run past it by a little (within
## STOP_REACHED_METRES), so an overshoot still reads as "here" and the authority holds the train.
## Found like a signal: the first route segment on the target's track, travelled in its direction,
## that reaches beyond the leading vehicle.
func get_stop_authority() -> float:
	var path: ActiveRailVehiclePath = self.get_active_path()
	if self.stop_target == null or path == null:
		return INF
	var front: float = self.get_front_distance()
	for segment_i: int in range(path.segments.size()):
		var seg_start: float = 0.0 if segment_i == 0 else path.segment_end_distances[segment_i - 1]
		var seg_end: float = path.segment_end_distances[segment_i]
		var segment: VehiclePathSegment = path.segments[segment_i]
		if seg_end < front - STOP_REACHED_METRES or segment.movement_dir != self.stop_target.direction:
			continue
		# Compare the track objects: tram and railway track numbers overlap.
		if segment.as_rail_track() != self.stop_target.track:
			continue
		var distance: float = RailSignalBlocks.track_to_path_distance(segment, seg_start, seg_end, self.stop_target.offset)
		if distance >= front - STOP_REACHED_METRES:
			return distance - front
	return INF

## Where the leading vehicle's centre is now, as a place on its track with the direction of travel:
## the start of a route to the next stop (RailRoutePath.find()). Null without a path.
func front_point() -> TrackStopPoint:
	return self._point_at(self.get_front_distance(), false)

## Where the rearmost vehicle's centre is now, travelling the other way: where the train's front will be
## once it reverses on the spot (reverse_from_current_spot()). For planning a section that starts by
## reversing (RailRouteSection.plan(), train routing step 4c). Null without a path.
func rear_point() -> TrackStopPoint:
	var rear: float = self.m_passed_since_start
	for veh3d: RailVehicle3D in self.train.vehicles:
		rear = minf(rear, self.get_vehicle_distance(veh3d))
	return self._point_at(rear, true)

## The place on its track at `distance` along the active path, travelling the path's way, or the other
## way when `against`.
func _point_at(distance: float, against: bool) -> TrackStopPoint:
	var path: ActiveRailVehiclePath = self.get_active_path()
	if path == null or path.segments.is_empty():
		return null
	var segment_i: int = path.get_segment_index(distance)
	var seg_start: float = 0.0 if segment_i == 0 else path.segment_end_distances[segment_i - 1]
	var segment: VehiclePathSegment = path.segments[segment_i]
	var offset: float = RailSignalBlocks.path_to_track_offset(segment, seg_start, path.segment_end_distances[segment_i], distance)
	var point: TrackStopPoint = TrackStopPoint.of(segment.as_rail_track(), offset, segment.movement_dir)
	return point.reversed() if against else point

## Whether the train stands at its stop target: within STOP_REACHED_METRES of it and at rest.
func is_at_stop_target() -> bool:
	return self.stop_target != null and absf(self.get_stop_authority()) <= STOP_REACHED_METRES \
		and is_zero_approx(self.speed_mps)
#endregion

## Distance to the stopping point before the first signal ahead on the known route that shows stop.
## A signal the leading vehicle's nose has already passed no longer applies.
func get_signal_authority() -> float:
	var store: RailSignalStore = RailSignalBlocks.get_store()
	var path: ActiveRailVehiclePath = self.get_active_path()
	if store == null or store.signals.is_empty() or path == null or not is_instance_valid(self.train):
		return INF
	var front: float = self.get_front_distance()
	var lead_half: float = 0.0
	for veh3d: RailVehicle3D in self.train.vehicles:
		if is_equal_approx(self.get_vehicle_distance(veh3d), front):
			lead_half = maxf(lead_half, RailSignalBlocks.half_length(veh3d))
	var ahead: Array = []
	for segment_i: int in range(path.segments.size()):
		var seg_start: float = 0.0 if segment_i == 0 else path.segment_end_distances[segment_i - 1]
		var seg_end: float = path.segment_end_distances[segment_i]
		if seg_end <= front:
			continue
		var segment: VehiclePathSegment = path.segments[segment_i]
		# Rail signals stand on railway track; a tram segment with the same track number isn't theirs.
		if not segment.is_rail():
			continue
		for rail_signal: RailSignalData in store.get_on_track(segment.track_num):
			if not rail_signal.protects(segment.movement_dir):
				continue
			var distance: float = RailSignalBlocks.track_to_path_distance(segment, seg_start, seg_end, rail_signal.offset)
			if distance > front + lead_half:
				ahead.append([distance, rail_signal, segment.movement_dir])
	if ahead.is_empty():
		return INF
	ahead.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var spans: Dictionary = RailSignalBlocks.occupancy(GlobalState.trains, self.train)
	for entry: Array in ahead:
		if not RailSignalBlocks.is_block_clear(entry[1], entry[2], store, spans):
			return entry[0] - lead_half - RailSignalBlocks.STOP_MARGIN_METRES - front
	return INF

## Slope under the train along its way, in per mille: positive uphill, negative downhill. Each vehicle counts with
## its own weight on its own piece of track, so a long train feels a short ramp only in part. The load belongs to
## the whole train, not to a wagon, so it is as if spread over all vehicles.
##
## Slopes count with MAP_DISTANCE_SCALE: the maps shorten the way between two places, but not the height between
## them, so the hills on the map are steeper than the ones they stand for.
func get_slope_permille() -> float:
	var path: ActiveRailVehiclePath = self.get_active_path()
	if path == null or path.curve == null or not is_instance_valid(self.train):
		return 0.0
	var way: float = path.curve.get_baked_length()
	var weighted: float = 0.0
	var mass: float = 0.0
	for veh3d: RailVehicle3D in self.train.vehicles:
		var veh_type: VehicleTypeData = veh3d.vehicle_obj.veh_type
		var centre: float = self.get_vehicle_distance(veh3d)
		# Measured over the vehicle's length (at least 2 m), which also evens out small bumps in the track.
		var half: float = maxf(veh_type.length_metres, 2.0) * 0.5
		var rear: float = clampf(centre - half, 0.0, way)
		var front: float = clampf(centre + half, 0.0, way)
		if front - rear < 0.5:
			continue
		var climb: float = path.curve.sample_baked(front).y - path.curve.sample_baked(rear).y
		var vehicle_kg: float = TrainDynamics.vehicle_mass_kg(veh_type)
		weighted += vehicle_kg * climb / (front - rear)
		mass += vehicle_kg
	return weighted / mass * 1000.0 * GameConstants.MAP_DISTANCE_SCALE if mass > 0.0 else 0.0

## Accelerate towards the driver's target, or brake for the target, the brake control or the authority end.
## Every step solves the equation of motion (RailPhysics.acceleration) for the forces acting right now:
## traction through the notched-up throttle, running resistance, slopes, and the brakes when slowing down.
## Slopes only count while driving. When braking, the driver brakes as much harder or softer as the slope needs,
## so the train stops as on level track: stop planning knows no slopes, and trains would overrun signals downhill.
func update_speed(delta_seconds: float) -> void:
	if self.derailed or not self.is_started:
		return
	var dynamics: TrainDynamics = self.get_dynamics()
	var target_mps: float = 0.0 if self.speed.brake_applied else clampf(self.speed.target, 0.0, 1.0) * dynamics.max_speed_mps
	## The route ahead must be known for at least the distance needed to stop from the next speed;
	## the path adds its own margin beyond that.
	if self.get_active_path() != null:
		var next_speed: float = self.speed_mps + dynamics.traction_acceleration(self.speed_mps) * delta_seconds
		self.get_active_path().ensure_lookahead(self.get_front_distance()
			+ dynamics.stopping_distance(next_speed) * GameConstants.MAP_DISTANCE_SCALE)
	## Authority is measured on the map; the physics needs the real distance it stands for.
	## Only the part of the brake build-up that has not happened yet still delays the stop.
	var response: float = TrainDynamics.brake_response_seconds() * (1.0 - self._brake_level)
	var authority_mps: float = dynamics.approach_speed(self.get_movement_authority() / GameConstants.MAP_DISTANCE_SCALE, response)
	var desired: float = minf(target_mps, authority_mps)
	var v: float = self.speed_mps
	var resistance: float = dynamics.resistance_force(v)
	var next: float = v
	if v <= desired and self._brake_level > 0.0:
		## Brakes still releasing: they keep dragging at their fading level, and no power is applied yet.
		self._brake_level = RailPhysics.approach_rate_limited(self._brake_level, 0.0, 1.0 / BRAKE_RELEASE_SECONDS, delta_seconds)
		var dragging: float = self._brake_level * dynamics.service_brake_force()
		var drag_deceleration: float = RailPhysics.deceleration(dynamics.mass_kg, v, dragging, resistance, 0.0, dynamics.mass_factor)
		next = maxf(0.0, v - drag_deceleration * delta_seconds)
	elif v <= desired:
		## Driving, or holding speed: power is applied gradually, like a driver notching up. Holding needs
		## traction too, or resistance would drag the train below its target every tick.
		## Standing with nothing requested is idling: the throttle stays shut so the next start is gradual.
		var throttle_goal: float = 1.0 if desired > 0.0 else 0.0
		## A consist without a motor can't be driven, so it doesn't roll downhill either.
		var grade: float = RailPhysics.grade_force(dynamics.mass_kg, self.get_slope_permille()) if dynamics.has_motor else 0.0
		self._throttle = RailPhysics.approach_rate_limited(self._throttle, throttle_goal, 1.0 / NOTCH_UP_SECONDS, delta_seconds)
		var acceleration: float = RailPhysics.acceleration(dynamics.mass_kg, v,
			dynamics.traction_force(v, self._throttle), resistance, grade, 0.0, dynamics.mass_factor)
		## The driver eases off rather than using everything a light engine has (see DRIVER_MAX_ACCELERATION).
		acceleration = minf(acceleration, DRIVER_MAX_ACCELERATION)
		## Never past the target, also downhill, and never backwards. Above the balancing speed acceleration
		## turns negative, so the train settles where traction equals resistance and slope instead of reaching
		## an unreachable target.
		next = clampf(v + acceleration * delta_seconds, 0.0, desired)
		## Full power and still too slow: creep on. The throttle must be open first, so starts stay gradual.
		if dynamics.has_motor and self._throttle >= 1.0:
			next = maxf(next, minf(v + HILL_CRAWL_ACCELERATION * delta_seconds, minf(desired, HILL_CRAWL_MPS)))
	else:
		## Power off before braking; it is notched up from zero again afterwards.
		self._throttle = 0.0
		## The brakes bite gradually along the train (see TrainDynamics.BRAKE_BUILD_UP_SECONDS).
		self._brake_level = RailPhysics.approach_rate_limited(self._brake_level, 1.0,
			1.0 / TrainDynamics.BRAKE_BUILD_UP_SECONDS, delta_seconds)
		## The driver's brake and a lowered target use the service brake. Only running over the planned
		## stopping curve (a signal or buffer suddenly closer) calls for the full brake. Following that curve,
		## each step lands back on it, so the effective rate there is the planned service rate.
		var full: bool = v > authority_mps
		var brake: float = self._brake_level * (dynamics.full_brake_force() if full else dynamics.service_brake_force())
		var deceleration: float = RailPhysics.deceleration(dynamics.mass_kg, v, brake, resistance, 0.0, dynamics.mass_factor)
		next = maxf(desired, v - deceleration * delta_seconds)
	self._set_speed_mps(next, dynamics.max_speed_mps)

## Keep the fraction shown by the UI in step with the physical speed.
func _set_speed_mps(value: float, max_speed: float = -1.0) -> void:
	self.speed_mps = maxf(value, 0.0)
	if max_speed < 0.0:
		max_speed = self.get_max_speed_mps()
	var fraction: float = self.speed_mps / max_speed if max_speed > 0.0 else 0.0
	## Avoid a change signal every physics tick while the speed holds.
	if fraction == self.speed.current:
		return
	self._writing_speed = true
	self.speed.current = fraction
	self._writing_speed = false

## External corrections of the fraction (tests, previews, coupling) set the physical speed.
func _on_current_speed_changed(value: float) -> void:
	if not self._writing_speed:
		self.speed_mps = maxf(value, 0.0) * self.get_max_speed_mps()
#endregion

## Route users access the configured path directly instead of assuming a child-node layout.
func get_active_path() -> ActiveRailVehiclePath:
	return self.active_path

## Advance by the current speed for this step, never past the rollout limit or the route end.
func move_forwards(delta_seconds: float) -> void:
	if self.derailed or self.get_active_path() == null:
		return
	## Real speed, scaled to the map (see GameConstants.MAP_DISTANCE_SCALE).
	var tick_dist: float = self.speed_mps * delta_seconds * GameConstants.MAP_DISTANCE_SCALE
	if is_zero_approx(tick_dist):
		return
	var rollout_remaining: float = self._rollout_end_distance - self.m_passed_since_start
	tick_dist = minf(tick_dist, rollout_remaining)
	self.get_active_path().ensure_lookahead(self.get_front_distance() + tick_dist)
	## In reverse, wagons lead the locomotive and must reach buffers first.
	var available: float = maxf(0.0, self.get_active_path().curve.get_baked_length() - self.get_front_distance())
	self.increase_m_passed(minf(tick_dist, available))
	self.update_segment_progress()
	self.place_vehicles()
	if tick_dist >= available:
		self.active_path_end_reached.emit(self.current_segment.end_node)
	elif tick_dist >= rollout_remaining:
		## Stay ready for the driver's next speed request.
		self._rollout_end_distance = INF
		self.speed.target = 0.0
		self._set_speed_mps(0.0)

## Carriages keep their physical order when the train travels backwards.
func get_vehicle_distance(veh3d: RailVehicle3D) -> float:
	return self.m_passed_since_start + veh3d.offset_to_first * (1.0 if self.is_reversed else -1.0)

func get_vehicle_segment(veh3d: RailVehicle3D) -> VehiclePathSegment:
	return active_path.segments[active_path.get_segment_index(get_vehicle_distance(veh3d))]

func is_parked() -> bool:
	return not derailed and is_zero_approx(speed.current) \
		and (not is_started or speed.brake_applied or is_zero_approx(speed.target))

## The leading vehicle centre determines how much path must be available ahead.
func get_front_distance() -> float:
	## The first vehicle leads normally; the last vehicle leads after reversing.
	var front_distance: float = self.m_passed_since_start
	for veh3d: RailVehicle3D in self.train.vehicles:
		front_distance = maxf(front_distance, self.get_vehicle_distance(veh3d))
	return front_distance

## A fork under the body of any vehicle is occupied, including a stopped wagon.
func occupies_path_distance(distance: float) -> bool:
	for veh3d: RailVehicle3D in self.train.vehicles:
		## Include half the body length on either side of the vehicle centre.
		var half_length: float = veh3d.vehicle_obj.veh_type.length_metres * 0.5
		if absf(self.get_vehicle_distance(veh3d) - distance) <= half_length + 0.01:
			return true
	return false

## Derailment freezes the current transforms and prevents movement or reversal.
func derail() -> void:
	self.derailed = true
	self.stop()

## Place every vehicle on its own piece of track, so rotation changes along each bend.
func place_vehicles() -> void:
	var path: ActiveRailVehiclePath = self.get_active_path()
	if path == null or path.curve.point_count < 2:
		return
	for veh3d: RailVehicle3D in self.train.vehicles:
		var distance: float = self.get_vehicle_distance(veh3d)
		var target_transf: Transform3D = get_rail_transform(distance, veh3d.vehicle_obj.veh_type.length_metres)
		if is_reversed != veh3d.faces_rear:
			target_transf = target_transf.rotated_local(Vector3.UP, PI)
		veh3d.global_transform = target_transf

## Where a vehicle of `vehicle_length` metres stands on top of the rails, with its middle at `distance` along the path.
func get_rail_transform(distance: float, vehicle_length: float) -> Transform3D:
	var pose: Transform3D = active_path.get_vehicle_transf(distance, vehicle_length * BOGIE_REACH)
	var segment: VehiclePathSegment = active_path.segments[active_path.get_segment_index(distance)]
	pose.origin += pose.basis.y * segment.as_rail_track().get_rail_head_height()
	return pose

## Keep the first vehicle's current track separate from the provisional route ahead.
func update_segment_progress() -> void:
	## Segment distances are measured on the assembled curve, not on track node counts.
	var segment_i: int = self.get_active_path().get_segment_index(self.m_passed_since_start)
	self.current_segment = self.get_active_path().segments[segment_i]
	self.m_passed_on_segment = self.m_passed_since_start
	if segment_i > 0:
		self.m_passed_on_segment -= self.get_active_path().segment_end_distances[segment_i - 1]
	self.direction = self.current_segment.movement_dir

func increase_m_passed(delta_m: float) -> void:
	self.m_passed_on_segment += delta_m
	self.m_passed_since_start += delta_m
#endregion

#region Reverse
## Reverse the retained curve at the exact distance, keeping all vehicles in place.
func reverse_from_current_spot() -> void:
	if self.derailed or self.get_active_path() == null:
		return
	self.stop()
	## Mirroring the distance preserves the same physical point on a reversed curve.
	var reversed_distance: float = self.get_active_path().curve.get_baked_length() - self.m_passed_since_start
	self.get_active_path().reverse_route()
	self.is_reversed = not self.is_reversed
	self.reversing.emit()
	self.m_passed_since_start = reversed_distance
	self.update_segment_progress()
	self.get_active_path().forget_route_ahead_of(self._nose_distance())
	self.get_active_path().ensure_lookahead(self.get_front_distance())
	self.place_vehicles()
	self.start()

## Where the leading vehicle's front end is along the active path: its centre plus half its body.
func _nose_distance() -> float:
	var nose: float = self.m_passed_since_start
	for veh3d: RailVehicle3D in self.train.vehicles:
		nose = maxf(nose, self.get_vehicle_distance(veh3d) + veh3d.vehicle_obj.veh_type.length_metres * 0.5)
	return nose
#endregion

## Simulation updates belong to movement rather than the train's scene composition.
func _physics_process(delta: float) -> void:
	if self.derailed:
		if self.is_started:
			self.stop()
		return
	if self.is_started:
		self.update_speed(delta)
		self.move_forwards(delta)

## Preserve the existing world-start signal as the explicit simulation start boundary.
func _on_world_ready() -> void:
	self.start()

## Reaching an unconnected track end stops the train before a later physics step can overshoot.
func _on_active_path_end_reached(reached_node: RailNodeData) -> void:
	Loggie.info("Train %d reaches end of track %d" % [self.train.num, self.current_segment.track_num])
	Loggie.info("Reached node: %d at %v" % [reached_node.index, reached_node.position])
	self.stop()

## A removed controller leaves its train stopped.
func _exit_tree() -> void:
	self.stop()
