## Drives a tram (a Train3D on tram track) along its RoutePlan. The visit order, servicing and
## passenger registration are shared with buses (AbstractRoutePlanExecutor), the rail driving (switches
## set on the way, waiting for occupied ones, arriving) with railway trains (AbstractRailPlanExecutor).
## This class finds the way over the tram network and stops the tram at each road stop.
##
## Where the tram's leading vehicle is now (TrainMovement.front_point()) and where it may stand at the
## next stop (TramTrackNetwork.stop_points(): one place per direction the stop serves) give the
## shortest RailRoutePath. A stop behind the tram is reached through a U-turn, like any way.
##
## Trams visit STOP points only (road stops, see TramTrackNetwork.stop_points()); depots and markers
## are road things. Added in tram routes step 4 (2026-11-27); rail driving moved to
## AbstractRailPlanExecutor in train routing step 4a (2026-12-06).
class_name TramPlanExecutor extends AbstractRailPlanExecutor

#region Plan validation
## Why `plan` cannot run on the tram `network`, or "" when it can: every point a stop on tram track,
## a tram path from each to the next (and back to the first when repeating), valid service at each.
static func validate_plan(plan: RoutePlan, network: TramTrackNetwork, stops: Dictionary, capacity: GoodsCapacity) -> String:
	if plan.points.size() < 2:
		return "Add at least two route points."
	var graph: RailNetworkGraph = network.graph()
	var first: Array[TrackStopPoint] = []
	var previous: Array[TrackStopPoint] = []
	for index: int in range(plan.points.size()):
		var point: RoutePoint = plan.points[index]
		if point == null:
			return "Point %d is missing." % (index + 1)
		if point.kind != RoutePoint.Kind.STOP:
			return "Point %d: trams can only visit stops." % (index + 1)
		var stop: RoadStationData = stops.get(point.target_num) as RoadStationData
		if stop == null:
			return "Point %d: the stop no longer exists." % (index + 1)
		var places: Array[TrackStopPoint] = network.stop_points(stop)
		if places.is_empty():
			return "Point %d: stop %s is not on tram track." % [index + 1, stop.get_display_name()]
		if index == 0:
			first = places
		elif not TramPlanExecutor._connected(graph, previous, places):
			return "No tram path from point %d to point %d." % [index, index + 1]
		var error: String = RoutePlan.validate_point_service(point, stops, GameTypes.resource_types, capacity)
		if not error.is_empty():
			return "Point %d: %s" % [index + 1, error]
		previous = places
	if plan.repeat_route and not TramPlanExecutor._connected(graph, previous, first):
		return "No tram path from point %d back to point 1." % plan.points.size()
	return ""

## Whether a tram standing at any of `from` can reach any of `to`.
static func _connected(graph: RailNetworkGraph, from: Array[TrackStopPoint], to: Array[TrackStopPoint]) -> bool:
	for a: TrackStopPoint in from:
		for b: TrackStopPoint in to:
			if RailRoutePath.find(graph, a, b) != null:
				return true
	return false
#endregion

#region Driving hooks
func _validate_start(vehicle: Node, plan: RoutePlan) -> String:
	var network: TramTrackNetwork = _network()
	if network == null:
		return "Tram network is unavailable."
	var tram: Train3D = vehicle
	var front: TrackStopPoint = tram.movement.front_point() if tram.movement != null else null
	if front == null or front.track == null:
		return "The tram is not on track."
	if front.track.infr_domain != EnumInfrDomain.TRAM:
		return "Only trams on tram track can drive route plans."
	return TramPlanExecutor.validate_plan(plan, network, _stops(), RouteTransferService.capacity_of(tram))

func _reach_point(vehicle: Node, point: RoutePoint) -> Reach:
	var tram: Train3D = vehicle
	var network: TramTrackNetwork = _network()
	var station: RoadStationData = _stops().get(point.target_num) as RoadStationData
	if network == null or station == null:
		stop(tram, "Route point no longer exists.")
		return Reach.FAILED
	var front: TrackStopPoint = tram.movement.front_point()
	if front == null:
		stop(tram, "The tram is not on track.")
		return Reach.FAILED
	var best: RailRoutePath = null
	var best_place: TrackStopPoint = null
	for place: TrackStopPoint in network.stop_points(station):
		if _is_at(front, place):
			_route = null
			_target = place
			return Reach.AT_POINT
		var route: RailRoutePath = RailRoutePath.find(network.graph(), front, place)
		if route != null and (best == null or route.length < best.length):
			best = route
			best_place = place
	if best == null:
		stop(tram, "No tram path to point %d." % (current_point + 1))
		return Reach.FAILED
	_assign_route(tram, best, best_place)
	status = _driving_status()
	return Reach.DRIVING

func _transit_mode() -> StringName:
	return EnumInfrDomain.TRAM

func _vehicle_noun() -> String:
	return "tram"
#endregion

#region Tram driving
static func _network() -> TramTrackNetwork:
	return Managers.tram_tracks.network if is_instance_valid(Managers.tram_tracks) else null
#endregion
