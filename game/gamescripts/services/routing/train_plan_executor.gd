## Drives a railway train (a Train3D on railway track) along its RoutePlan (train routing step 4b,
## 2026-12-06). The visit order, servicing and passenger registration are shared with buses and trams
## (AbstractRoutePlanExecutor), the rail driving (switches set on the way, waiting for occupied ones,
## arriving) with trams (AbstractRailPlanExecutor). Red signals stop the train by themselves
## (TrainMovement.get_signal_authority()).
##
## This class finds the way over the railway network (RailsLoader.get_network_graph(), which turns
## round at track ends) as RailRouteSection, section by section:
##   - At a rail stop the train stands centred: its leading vehicle's centre is driven to
##     RailStopPlaces.targets_for() (step 1). It stops there even with nothing to do, as trains call at
##     stations.
##   - A rail marker is a waypoint: the train runs through it without stopping, its leading vehicle's
##     centre passing the marker's place. Unless the next section starts by reversing there: then the
##     train stands centred on the marker, as at a stop. That is how a route reverses at a chosen spot.
##
## Reversing (step 4c; user decision: trains simply reverse, no running round):
##   - In place: a standing train may set off the other way when that is cheaper (RailRouteSection,
##     planned with TrainMovement.rear_point()). It reverses on the spot and the section is planned
##     again from its new front.
##   - At a track end on the way (RailRoutePath.reversals): the train drives only as far as that end,
##     its leading vehicle's nose TURN_CLEARANCE_METRES short of it, reverses, and plans afresh from
##     there. Only switches short of the turn are set before it.
## After reversing, the last vehicle leads; stop targets use whichever vehicle leads on arrival.
## Not handled yet: a train longer than the track it turns on (its tail still stands on the switch it
## has to take back), see the train routing plan.
class_name TrainPlanExecutor extends AbstractRailPlanExecutor

## How far the leading vehicle's nose stays short of a track end the train turns at.
const TURN_CLEARANCE_METRES: float = 1.0

## The train is driving to a track end to turn there, not to the current point itself.
var _turning: bool = false

#region Driving hooks
func _validate_start(vehicle: Node, plan: RoutePlan) -> String:
	var rails: RailsLoader = _rails()
	if rails == null:
		return "Railway network is unavailable."
	var train: Train3D = vehicle
	var front: TrackStopPoint = train.movement.front_point() if train.movement != null else null
	if front == null or front.track == null:
		return "The train is not on track."
	if front.track.infr_domain != EnumInfrDomain.RAIL:
		return "Only trains on railway track can drive railway route plans."
	return RailRouteSection.validate_plan(plan, rails.get_network_graph(), _stops(), rails.track_storage, rails.markers,
		RouteTransferService.capacity_of(train))

## Forget the section, including a turn on the way.
func _reset_driving(vehicle: Node) -> void:
	_turning = false
	super(vehicle)

func _reach_point(vehicle: Node, point: RoutePoint) -> Reach:
	var train: Train3D = vehicle
	var rails: RailsLoader = _rails()
	var places: Array[TrackStopPoint] = []
	if rails != null:
		places = RailStopPlaces.for_point(point, _stops(), rails.track_storage, rails.markers)
	if places.is_empty():
		stop(train, "Route point no longer exists.")
		return Reach.FAILED
	var front: TrackStopPoint = train.movement.front_point()
	if front == null:
		stop(train, "The train is not on track.")
		return Reach.FAILED
	var at_stop: bool = point.kind == RoutePoint.Kind.STOP
	for place: TrackStopPoint in places:
		var aim: TrackStopPoint = _lead_target(train, place) if at_stop else place
		if _is_at(front, aim):
			_route = null
			_target = aim
			return Reach.AT_POINT
	var graph: RailNetworkGraph = rails.get_network_graph()
	# Only a standing train may reverse before setting off; a moving one passes on.
	var rear: TrackStopPoint = train.movement.rear_point() if is_zero_approx(train.movement.speed_mps) else null
	var section: RailRouteSection = RailRouteSection.plan(graph, front, rear, places)
	if section != null and section.reverse_first:
		train.movement.reverse_from_current_spot()
		section = RailRouteSection.plan(graph, train.movement.front_point(), null, places)
	if section == null:
		stop(train, "No rail path to point %d." % (current_point + 1))
		return Reach.FAILED
	_turning = not section.path.reversals.is_empty()
	if _turning:
		var turn: TrackStopPoint = _turn_place(train, section.path.reversals[0])
		_assign_route(train, section.path, turn, true, section.path.reversal_metres[0])
		status = "Driving to point %d of %d, turning on the way" % [current_point + 1, _plan.points.size()]
		return Reach.DRIVING
	var stand: bool = at_stop or _turns_after(section.target)
	_assign_route(train, section.path, _lead_target(train, section.target) if stand else section.target, stand)
	status = _driving_status()
	return Reach.DRIVING

## Standing at the track end of a turn: reverse there and plan the rest of the section afresh.
func _tick_navigation(vehicle: Node) -> bool:
	if super(vehicle):
		return true
	var train: Train3D = vehicle
	if _turning and _route != null and not _waiting_for_switch and train.movement.is_at_stop_target():
		_turning = false
		train.movement.reverse_from_current_spot()
		_begin_visit(train)
		return true
	return false

## Not at the point while only driving to a turn on the way.
func _has_arrived(vehicle: Node) -> bool:
	return not _turning and super(vehicle)

func _transit_mode() -> StringName:
	return EnumInfrDomain.RAIL

## Where a marker is, for the passenger route's section lengths (stops are placed by their interchange).
func _point_position(point: RoutePoint) -> Vector3:
	return TrainPlanExecutor.point_position(point, _stops())

## The same without a train, so a line nobody drives yet still gets its section lengths
## (PassengerTransitManager): the world position of a rail point, Vector3.INF if gone.
static func point_position(point: RoutePoint, stops: Dictionary) -> Vector3:
	var rails: RailsLoader = _rails()
	if rails == null:
		return Vector3.INF
	var places: Array[TrackStopPoint] = RailStopPlaces.for_point(point, stops, rails.track_storage, rails.markers)
	return places[0].world_position() if not places.is_empty() else Vector3.INF

func _vehicle_noun() -> String:
	return "train"
#endregion

#region Train driving
static func _rails() -> RailsLoader:
	return Managers.rails if is_instance_valid(Managers.rails) else null

## Where the leading vehicle's centre stands for the whole train to stand centred on `centre`, with the
## vehicle that leads now (after a reversal the last one).
func _lead_target(train: Train3D, centre: TrackStopPoint) -> TrackStopPoint:
	return RailStopPlaces.lead_place(centre, RailStopPlaces.lead_distance_of(train))

## Where the leading vehicle's centre stops to turn at `end` (a track end, travelling towards it): its
## nose TURN_CLEARANCE_METRES short of the end.
func _turn_place(train: Train3D, end: TrackStopPoint) -> TrackStopPoint:
	var leading: RailVehicle3D = train.vehicles.back() if train.movement.is_reversed else train.vehicles[0]
	var short: float = RailSignalBlocks.half_length(leading) + TURN_CLEARANCE_METRES
	var length: float = end.track.curve.get_baked_length()
	var back: float = -short if end.direction == Enums.PathDirection.TRACK_NODES_INCREASE else short
	return TrackStopPoint.of(end.track, clampf(end.offset + back, 0.0, length), end.direction)

## Whether the section after the current point starts by reversing there, for a train arriving at
## `arrival`: then the train stands at the point (a marker it would otherwise pass) to reverse.
func _turns_after(arrival: TrackStopPoint) -> bool:
	var next_index: int = current_point + 1
	if next_index >= _plan.points.size():
		if not _plan.repeat_route:
			return false
		next_index = 0
	var rails: RailsLoader = _rails()
	var next_places: Array[TrackStopPoint] = RailStopPlaces.for_point(_plan.points[next_index], _stops(), rails.track_storage, rails.markers)
	if next_places.is_empty():
		return false
	var next: RailRouteSection = RailRouteSection.plan(rails.get_network_graph(), arrival, arrival.reversed(), next_places)
	return next != null and next.reverse_first
#endregion
