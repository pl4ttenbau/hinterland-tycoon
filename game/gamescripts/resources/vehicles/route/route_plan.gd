## An itinerary owns visits and transfer instructions; execution progress is separate.
##
## Shared by every vehicle on automatic routes: buses (RoadPlanExecutor) and, from tram routes step 4,
## trams. Both visit the same road stops, run the same load/unload actions and serve passengers the
## same way. How a vehicle gets from one point to the next is the executor's business, not the plan's:
## a bus follows the road network, a tram its rails. Until 2026-11-27 this was RoadRoutePlan.
## validate() still checks road paths between the points, as buses need; trams validate their own way.
class_name RoutePlan extends Resource

@export var points: Array[RoutePoint] = []
## After the final visit, navigate back to the first and repeat its actions.
@export var repeat_route: bool = false

## Legacy plans identify some visits by their road and authored node index.
func references_road_nodes(road_num: int) -> bool:
	for point: RoutePoint in points:
		if point != null and point.kind == RoutePoint.Kind.NODE and point.road_num == road_num:
			return true
	return false


## Whether vehicles on this plan stop at stop `stop_num`, as a passenger sees it: unlike references_stop(),
## driving through without stopping (EnumStopService.PASS_THROUGH) doesn't count.
func calls_at(stop_num: int) -> bool:
	for point: RoutePoint in points:
		if point != null and point.kind == RoutePoint.Kind.STOP and point.target_num == stop_num \
				and point.service != EnumStopService.PASS_THROUGH:
			return true
	return false


## Whether the plan visits stop `stop_num`: such a stop must not be erased under it (StopEraser).
func references_stop(stop_num: int) -> bool:
	for point: RoutePoint in points:
		if point != null and point.kind == RoutePoint.Kind.STOP and point.target_num == stop_num:
			return true
	return false


## Return a reviewable error without modifying either the plan or its inventories.
func validate(network: RoadPathfinder, roads: RoadStore, stops: Dictionary, depots: Array[RoadDepotData], goods: Dictionary, capacity: GoodsCapacity, markers: RoadMarkerStore = null) -> String:
	if points.size() < 2:
		return "Add at least two route points."
	var previous: RoadNode
	var first: RoadNode
	for index: int in range(points.size()):
		var point: RoutePoint = points[index]
		if point == null:
			return "Point %d is missing." % (index + 1)
		var node: RoadNode = point.resolve(roads, stops, depots, markers)
		if node == null:
			return "Point %d has an invalid road anchor." % (index + 1)
		if index == 0:
			first = node
		if previous != null and network.find_path(previous, node).is_empty():
			return "No road path from point %d to point %d." % [index, index + 1]
		var error: String = validate_point_service(point, stops, goods, capacity)
		if not error.is_empty():
			return "Point %d: %s" % [index + 1, error]
		previous = node
	if repeat_route and network.find_path(previous, first).is_empty():
		return "No road path from point %d back to point 1." % points.size()
	return ""

## Only physical stops have inventories today. Nodes/depots remain navigation points. Checks CUSTOM
## points only.
## Public so executors that check paths their own way (TramPlanExecutor) validate service the same.
static func validate_point_service(point: RoutePoint, stops: Dictionary, goods: Dictionary, capacity: GoodsCapacity) -> String:
	# Only the player's own setup can be wrong. AUTO works out what fits the vehicle and the stop
	# (StopServiceRules), PASS_THROUGH serves nothing.
	if point.service != EnumStopService.CUSTOM:
		return ""
	if not point.actions.is_empty() and point.kind != RoutePoint.Kind.STOP:
		return "Load/unload actions require a stop."
	if point.serve_passengers:
		var error: String = point.passenger_service_error(stops, capacity)
		if not error.is_empty():
			return error
	for action: RouteAction in point.actions:
		if action == null:
			return "Missing transfer action."
		var error: String = action.validate(goods, stops, capacity)
		if not error.is_empty():
			return error
	return ""
