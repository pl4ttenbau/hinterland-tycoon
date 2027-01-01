extends Node

## Count failures explicitly so the headless command exits unsuccessfully on a regression.
var failures: int = 0
## Track data and fork data use the same managers as the game, without loading a world.
var rails: RailsLoader
var forks: RailJunctionLoader

func _ready() -> void:
	self._run.call_deferred()

## Report all failures in one run instead of stopping at the first assertion.
func check(condition: bool, message: String) -> void:
	if not condition:
		self.failures += 1
		push_error(message)

## Marker positions and order must match the current route, without obsolete branch balls.
func check_markers(path: ActiveRailVehiclePath, message: String) -> void:
	## Marker height is deliberately raised above the track for visibility.
	var markers: Array[Node] = path.get_node(ActiveRailVehiclePath.DEBUG_MARKERS_PARENT_NAME).get_children()
	self.check(markers.size() == path.curve.point_count, message + ": one ball per curve point")
	for point_i: int in range(mini(markers.size(), path.curve.point_count)):
		self.check(markers[point_i].position.is_equal_approx(path.curve.get_point_position(point_i) + Vector3.UP * 0.8), message + ": current route position")

## Build simple fixture tracks with the production curve-building code.
func make_track(num: int, points: Array[Vector3]) -> RailTrackData:
	## Keep fixture IDs deterministic, including valid track number zero.
	var track := RailTrackData.new()
	track.num = num
	for point_i: int in range(points.size()):
		track.add_node(RailNodeData.of(point_i, points[point_i], track), false)
	track.build_curve()
	self.rails.track_storage.add(track)
	return track

## Attach two branches to a root track at one physical switch.
func make_fork(root_track: RailTrackData, branches: Array[RailTrackData]) -> RailJunctionData:
	## The loader groups endpoint records that share this position.
	var connected_tracks: Array[RailTrackData] = [root_track]
	connected_tracks.append_array(branches)
	for track: RailTrackData in connected_tracks:
		## Root exits at its last node; branches start at their first node.
		var node_fork := RailJunctionArm.new()
		node_fork.railNode = track.nodes.back() if track == root_track else track.nodes[0]
		node_fork.static_track = track == root_track
		node_fork.railNode.fork = node_fork
		self.forks.add_new_or_connection(node_fork)
	## Initialize before creating the train, matching the normal map loading sequence.
	var fork: RailJunctionData = self.forks.get_fork_at_pos(root_track.nodes.back().position)
	fork.setting.init_current_setting()
	return fork

## Use bare vehicle nodes so tests need neither imported meshes nor a terrain scene.
func make_train(track: RailTrackData, distance: float, lengths: Array[float]) -> Train3D:
	## Instantiate the real train scene to keep its child hierarchy intact.
	var train: Train3D = load(Train3D.EMPTY_SCENE_PATH).instantiate()
	train.movement.direction = Enums.PathDirection.TRACK_NODES_INCREASE
	train.movement.last_node = track.nodes[0]
	for length: float in lengths:
		## Only length affects path following and fork occupancy.
		var vehicle := RailVehicle3D.new()
		vehicle.train3d = train
		vehicle.vehicle_obj = VehicleData.new()
		vehicle.vehicle_obj.veh_type = VehicleTypeData.new()
		vehicle.vehicle_obj.veh_type.length_metres = length
		train.add_vehicle(vehicle, train.vehicles.is_empty())
	train.movement.init_segment_path()
	train.movement.m_passed_since_start = distance
	train.movement.get_active_path().ensure_lookahead(train.movement.get_front_distance())
	self.get_tree().root.add_child(train)
	train.movement.update_segment_progress()
	train.movement.place_vehicles()
	return train

func _run() -> void:
	## Route markers are off in the game; the marker checks need them.
	ActiveRailVehiclePath.show_debug = true
	self.rails = RailsLoader.new()
	Managers.rails = self.rails
	self.forks = RailJunctionLoader.new()
	Managers.forks = self.forks
	## Two exits differ immediately beyond a junction at twenty metres.
	var approach := self.make_track(0, [Vector3.ZERO, Vector3(0, 0, -10), Vector3(0, 0, -20)])
	var straight := self.make_track(1, [Vector3(0, 0, -20), Vector3(0, 0, -30), Vector3(0, 0, -60)])
	var branch := self.make_track(2, [Vector3(0, 0, -20), Vector3(10, 0, -30), Vector3(40, 0, -40)])
	var fork := self.make_fork(approach, [straight, branch])
	var train := self.make_train(approach, 17.9, [4.0, 6.0, 8.0])
	var path: ActiveRailVehiclePath = train.movement.get_active_path()
	self.check(path.segments.size() == 2, "A route is available before entering the fork")
	self.check(path.curve.point_count == 5, "The junction appears only once in the joined curve")
	self.check_markers(path, "Initial route markers")
	self.check(is_equal_approx(train.vehicles[2].offset_to_first, 12.0), "Mixed vehicle lengths produce correct cumulative spacing")
	## Save the train pose to prove switching ahead leaves the occupied geometry alone.
	var before: Transform3D = train.locomotive.global_transform
	fork.setting.current.connected = 2
	self.check(not train.movement.derailed, "Switching ahead does not derail the train")
	self.check(path.segments.back().track_num == 2, "Switching ahead rebuilds the planned branch")
	self.check_markers(path, "Switched route markers")
	train.movement.place_vehicles()
	self.check(train.locomotive.global_transform.is_equal_approx(before), "Switching ahead preserves the train pose")
	## The branch leaves at 45 degrees. The train must still run where its rails are drawn, by the branch's own curve.
	var boundary: float = path.segment_end_distances[0]
	var off_rails: float = 0.0
	for step: int in range(int(branch.length() * 2.0)):
		var on_path: Vector3 = path.curve.sample_baked(boundary + step * 0.5)
		off_rails = maxf(off_rails, branch.curve.get_closest_point(on_path).distance_to(on_path))
	self.check(off_rails < 0.02, "The train follows the drawn rails behind a kinked joint (%.3f m off)" % off_rails)
	## On the straight approach both ways of placing agree: same spot, same end in front.
	var one_point: Transform3D = path.get_transf_at_m_passed(10.0)
	var two_points: Transform3D = path.get_vehicle_transf(10.0, 2.0)
	self.check(two_points.origin.distance_to(one_point.origin) < 0.01 and two_points.basis.z.dot(one_point.basis.z) > 0.999
		and two_points.basis.y.dot(Vector3.UP) > 0.999, "A vehicle on two points faces the way the track runs")
	## Resting on two points, a vehicle turns bit by bit across the kink, and never jumps.
	var turned: float = 0.0
	var sharpest: float = 0.0
	var widest_step: float = 0.0
	var last_pose: Transform3D = path.get_vehicle_transf(boundary - 3.0, 2.0)
	for step: int in range(1, 121):
		var next_pose: Transform3D = path.get_vehicle_transf(boundary - 3.0 + step * 0.05, 2.0)
		var turn: float = rad_to_deg(last_pose.basis.z.angle_to(next_pose.basis.z))
		turned += turn
		sharpest = maxf(sharpest, turn)
		widest_step = maxf(widest_step, last_pose.origin.distance_to(next_pose.origin))
		last_pose = next_pose
	self.check(turned > 35.0, "The vehicle turns into the branch (%.1f degrees)" % turned)
	self.check(sharpest < 2.5, "Without a jerk: at most %.2f degrees per 5 cm" % sharpest)
	self.check(widest_step < 0.08, "Nor does it jump sideways: at most %.3f m per 5 cm" % widest_step)
	## Rotation must change between nodes, not only when crossing a rail node.
	var heading_a: Vector3 = path.get_transf_at_m_passed(boundary + 1.0).basis.z
	var heading_b: Vector3 = path.get_transf_at_m_passed(boundary + 12.0).basis.z
	self.check(heading_a.dot(heading_b) < 0.999, "Rotation changes along the bend between rail nodes")
	## A route that turns while it climbs must not bank the vehicles. The curve's transported up vectors
	## drift on such routes; the pose rebuilt from world up keeps every vehicle's side axis level.
	var spiral := self.make_track(4, [Vector3(200, 0, 0), Vector3(220, 2, -10), Vector3(230, 5, -30),
		Vector3(220, 8, -50), Vector3(200, 11, -55), Vector3(185, 13, -40), Vector3(190, 15, -20), Vector3(210, 17, -5)])
	var spiral_train := self.make_train(spiral, 5.0, [4.0])
	var spiral_path: ActiveRailVehiclePath = spiral_train.movement.get_active_path()
	var max_roll: float = 0.0
	var climbs: bool = false
	for step: int in range(int(spiral_path.curve.get_baked_length())):
		var pose: Transform3D = spiral_path.get_vehicle_transf(float(step), 1.4)
		max_roll = maxf(max_roll, absf(pose.basis.x.dot(Vector3.UP)))
		climbs = climbs or absf(pose.basis.z.dot(Vector3.UP)) > 0.05
	self.check(max_roll < 0.001, "Vehicles do not bank on a climbing curve (max roll %.4f)" % max_roll)
	self.check(climbs, "Vehicles still pitch with the grade")
	spiral_train.free()
	## Crossing a boundary advances onto the already planned segment with no transform tween.
	var moving_train := self.make_train(approach, 19.0, [4.0])
	moving_train.movement.start()
	moving_train.movement.speed.current = 1.0
	moving_train.movement.move_forwards(0.5)
	self.check(moving_train.movement.current_segment.track_num == 2, "Movement crosses onto the selected branch")
	self.check(is_equal_approx(moving_train.movement.m_passed_since_start,
		19.0 + TrainDynamics.LEGACY_MAX_SPEED_MPS * 0.5 * GameConstants.MAP_DISTANCE_SCALE), "Movement advances by this physics step's exact map distance")
	moving_train.free()
	## Both reversals preserve locomotive and wagon poses, including their facing direction.
	train.movement.m_passed_since_start = 16.0
	train.movement.place_vehicles()
	var poses: Array[Transform3D] = []
	for vehicle: RailVehicle3D in train.vehicles:
		poses.append(vehicle.global_transform)
	train.movement.start()
	## Reversal must drop the forward speed before constructing its return route.
	train.movement.speed.current = 0.5
	train.movement.reverse_from_current_spot()
	self.check(is_zero_approx(train.movement.speed_mps) and train.movement.is_started, "Reversing restarts from a standstill")
	self.check_markers(path, "Reversed route markers")
	for vehicle_i: int in range(train.vehicles.size()):
		self.check(train.vehicles[vehicle_i].global_position.distance_to(poses[vehicle_i].origin) < 0.03, "Reversing preserves every vehicle position")
		self.check(train.vehicles[vehicle_i].global_basis.z.dot(poses[vehicle_i].basis.z) > 0.999, "Reversing preserves vehicle facing")
	train.movement.reverse_from_current_spot()
	self.check(not train.movement.is_reversed, "Two reversals restore forward travel")
	## Switch beneath a wagon while the locomotive has already cleared the fork.
	train.movement.m_passed_since_start = 26.0
	train.movement.place_vehicles()
	train.movement.start()
	before = train.vehicles[1].global_transform
	fork.setting.current.connected = 1
	self.check(train.movement.derailed and not train.movement.is_started, "Switching beneath a wagon derails and stops the train")
	self.check_markers(path, "Derailed route markers")
	self.check(not train.movement.start(), "A derailed train cannot restart")
	train.movement.move_forwards(1.0)
	train.movement.reverse_from_current_spot()
	self.check(train.vehicles[1].global_transform.is_equal_approx(before), "Derailed vehicles stay frozen")
	## Buffer handling must clamp distance even when one frame overshoots the track end.
	var buffer_train := self.make_train(straight, 39.0, [4.0])
	buffer_train.movement.start()
	buffer_train.movement.speed.current = 1.0
	buffer_train.movement.move_forwards(10.0)
	self.check(not buffer_train.movement.is_started, "Buffer stops the train")
	self.check(is_equal_approx(buffer_train.movement.m_passed_since_start, 40.0), "Buffer overshoot is clamped")
	## A powered train brakes for the end of its known route instead of hitting the buffer.
	var long_track := self.make_track(3, [Vector3(100, 0, 0), Vector3(100, 0, -300)])
	var braking_train := self.make_train(long_track, 0.0, [10.0])
	var engine_type: VehicleTypeData = braking_train.locomotive.vehicle_obj.veh_type
	engine_type.has_motor = true
	engine_type.max_speed_kmh = 36
	engine_type.mass_tonnes = 20.0
	engine_type.tractive_effort_kn = 10.0
	braking_train.movement.start()
	var top_speed: float = 0.0
	var last_speed: float = 0.0
	for _step: int in range(60 * 200):
		if not braking_train.movement.is_started:
			break
		braking_train.movement.update_speed(1.0 / 60.0)
		last_speed = braking_train.movement.speed_mps
		top_speed = maxf(top_speed, last_speed)
		braking_train.movement.move_forwards(1.0 / 60.0)
	self.check(not braking_train.movement.is_started and is_equal_approx(braking_train.movement.m_passed_since_start, 300.0),
		"A powered train stops exactly at the end of its route")
	self.check(is_equal_approx(top_speed, 10.0) and last_speed < 0.05, "It reaches full speed and has braked almost to a standstill at the end")
	self.check(PathCurveUtils.get_reversed_direction(Enums.PathDirection.TRACK_NODES_INCREASE) == Enums.PathDirection.TRACK_NODES_DECREASE, "Increasing direction reverses correctly")
	self.check(PathCurveUtils.get_reversed_direction(Enums.PathDirection.TRACK_NODES_DECREASE) == Enums.PathDirection.TRACK_NODES_INCREASE, "Decreasing direction reverses correctly")
	## A stationary locomotive occupying the switch must also derail immediately.
	var occupied_train := self.make_train(approach, 19.0, [4.0])
	fork.setting.current.connected = 2
	self.check(occupied_train.movement.derailed, "Switching beneath a stationary locomotive derails it")
	## A switch already cleared by the whole train cannot reroute or derail it.
	var cleared_train := self.make_train(approach, 35.0, [4.0, 6.0])
	var cleared_curve: Curve3D = cleared_train.movement.get_active_path().curve
	fork.setting.current.connected = 1
	self.check(not cleared_train.movement.derailed, "Switching behind a cleared train is harmless")
	self.check(cleared_train.movement.get_active_path().curve == cleared_curve, "Switching behind preserves the travelled route")
	## Entering the root track from a branch exercises track zero and decreasing direction.
	var return_train := self.make_train(branch, 25.0, [4.0])
	return_train.movement.reverse_from_current_spot()
	return_train.movement.get_active_path().ensure_lookahead(return_train.movement.get_front_distance() + 20.0)
	self.check(return_train.movement.get_active_path().segments.back().track_num == 0, "Reverse route can connect to track zero")
	self.check(return_train.movement.get_active_path().segments.back().movement_dir == Enums.PathDirection.TRACK_NODES_DECREASE, "A reversed connection uses decreasing track nodes")
	## Like a train out of a depot: it leaves the branch, the switch is set back to the straight track
	## behind it, then it reverses. It must take the straight track, not drive back into the branch.
	fork.setting.current.connected = 2
	var branch_end: float = return_train.movement.get_active_path().segment_end_distances[0]
	# Driving there would extend the route on the way; the jump needs the root track laid first.
	return_train.movement.get_active_path().ensure_lookahead(branch_end + 12.0)
	return_train.movement.m_passed_since_start = branch_end + 12.0
	return_train.movement.update_segment_progress()
	return_train.movement.place_vehicles()
	fork.setting.current.connected = 1
	self.check(not return_train.movement.derailed, "Setting the switch back behind the train is harmless")
	return_train.movement.reverse_from_current_spot()
	var back_path: ActiveRailVehiclePath = return_train.movement.get_active_path()
	self.check(back_path.segments.back().track_num == 1, "After reversing the train follows the switch as set now")
	self.check(back_path.segments.all(func(segment: VehiclePathSegment) -> bool: return segment.track_num != 2),
		"The branch it came from is no longer on its route")
	self.check_markers(back_path, "Rebuilt route markers after reversing")
	## Releasing trains must disconnect Resource listeners that outlive their scene nodes.
	train.free()
	buffer_train.free()
	braking_train.free()
	occupied_train.free()
	cleared_train.free()
	return_train.free()
	self.check(fork.setting.current.setting_changed.get_connections().is_empty(), "Freed trains release fork listeners")
	## Break fixture data cycles normally retained for the lifetime of a loaded map.
	for track: RailTrackData in [approach, straight, branch, long_track, spiral]:
		for rail_node: RailNodeData in track.nodes:
			if rail_node.fork != null:
				rail_node.fork.railNode = null
				rail_node.fork = null
	fork.setting.parent = null
	self.rails.free()
	self.forks.free()
	print("Train path tests: ", self.failures, " failures")
	self.get_tree().quit(0 if self.failures == 0 else 1)
