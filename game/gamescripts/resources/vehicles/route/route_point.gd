## Stable map references, independent of rendered nodes and current scene paths.
##
## One visit of a RoutePlan, shared by buses and trams (was RoadRoutePoint until 2026-11-27). A STOP
## point names a road stop, which trams use too (they stand at road stops; see
## TramTrackNetwork.stop_points()). resolve() and the DEPOT/MARKER/NODE kinds are still about roads:
## they give the road node a bus drives to. Trams resolve their stops on the tram network instead.
class_name RoutePoint extends Resource

## Keep old numeric kinds stable for existing plans; NODE is no longer offered by the UI.
enum Kind { NODE, STOP, DEPOT, MARKER }
@export var kind: Kind = Kind.NODE
@export var road_num: int = -1
@export var node_index: int = -1
@export var target_num: int = -1
@export var actions: Array[RouteAction] = []
## Board and alight passengers automatically at this stop: passengers get off when they have
## arrived or should change here, and get on when the route brings them closer to their target
## (PassengerTransitManager). Runs before the explicit actions. Only for STOP points whose stop
## belongs to an interchange, and only for vehicles that carry passengers.
@export var serve_passengers: bool = false

## Resolve fresh when validating; deleted or changed anchors must not silently retarget.
func resolve(roads: RoadStore, stops: Dictionary, depots: Array[RoadDepotData], markers: RoadMarkerStore = null) -> RoadNode:
	if kind == Kind.MARKER:
		var marker: RoadMarkerData = markers.get_by_num(target_num) if markers != null else null
		return marker.route_anchor(roads) if marker != null else null
	var road_id: int = road_num
	var index: int = node_index
	if kind == Kind.STOP:
		var stop: RoadStationData = stops.get(target_num) as RoadStationData
		if stop == null:
			return null
		return stop.route_anchor(roads)
	elif kind == Kind.DEPOT:
		var depot: RoadDepotData = _find_depot(depots)
		if depot == null or depot.road_pos not in ["START", "END"]:
			return null
		road_id = depot.road_num
		var depot_road: RoadData = roads.find(road_id)
		if depot_road == null:
			return null
		index = 0 if depot.road_pos == "START" else depot_road.nodes.size() - 1
	elif kind != Kind.NODE:
		return null
	var road: RoadData = roads.find(road_id)
	return road.nodes[index] if road != null and index >= 0 and index < road.nodes.size() else null

## Why automatic passenger service cannot run here, or "" when it can: passengers travel between
## interchanges, so the point must be a stop that belongs to one, and the vehicle (its `capacity`)
## must carry passengers. Checked when the option is ticked and again when the plan starts.
func passenger_service_error(stops: Dictionary, capacity: GoodsCapacity) -> String:
	if RoadTransitRouteBuilder.stop_interchange(self, stops) < 0:
		return "Automatic passenger service needs a stop that belongs to an interchange."
	if capacity == null or capacity.goods_cat != BaseGoodsType.ResourceCategory.PASSENGER:
		return "This vehicle cannot carry passengers."
	return ""

func _find_depot(depots: Array[RoadDepotData]) -> RoadDepotData:
	for depot: RoadDepotData in depots:
		if depot.num == target_num:
			return depot
	return null

func describe() -> String:
	match kind:
		Kind.STOP: return "Stop %d%s" % [target_num, " (passengers)" if serve_passengers else ""]
		Kind.DEPOT: return "Depot %d" % target_num
		Kind.MARKER: return "Marker %d" % target_num
	return "Road %d / node %d" % [road_num, node_index]
