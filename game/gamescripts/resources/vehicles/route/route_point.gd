## Stable map references, independent of rendered nodes and current scene paths.
##
## One visit of a RoutePlan, shared by buses and trams (was RoadRoutePoint until 2026-11-27). A STOP
## point names a road stop, which trams use too (they stand at road stops; see
## TramTrackNetwork.stop_points()). resolve() and the DEPOT/MARKER/NODE kinds are still about roads:
## they give the road node a bus drives to. Trams resolve their stops on the tram network instead.
##
## Trains (train routing step 2c, 2026-12-06): a STOP point names a rail stop and a RAIL_MARKER point a
## rail waypoint (RailMarkerData). Where a train stands for either comes from RailStopPlaces.for_point().
class_name RoutePoint extends Resource

## Keep old numeric kinds stable for existing plans; NODE is no longer offered by the UI. MARKER is a
## road marker; RAIL_MARKER its own kind so rail marker 3 and road marker 3 are never the same place.
enum Kind { NODE, STOP, DEPOT, MARKER, RAIL_MARKER }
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
## How the vehicle serves this point (EnumStopService). `actions` and `serve_passengers` only count
## for CUSTOM; AUTO works out its own (StopServiceRules) and PASS_THROUGH serves nothing. Defaults to
## CUSTOM so plans made before AUTO existed behave as before; the route dialog makes new stops AUTO.
@export var service: StringName = EnumStopService.CUSTOM

## Whether `a` and `b` name the same place: the same stop, depot or marker, or the same road node.
## How each is served doesn't count. False when either is null.
static func same_place(a: RoutePoint, b: RoutePoint) -> bool:
	if a == null or b == null or a.kind != b.kind:
		return false
	if a.kind == Kind.NODE:
		return a.road_num == b.road_num and a.node_index == b.node_index
	return a.target_num == b.target_num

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
	if RouteTransitBuilder.stop_interchange(self, stops) < 0:
		return "Automatic passenger service needs a stop that belongs to an interchange."
	if capacity == null or capacity.goods_cat != BaseGoodsType.ResourceCategory.PASSENGER:
		return "This vehicle cannot carry passengers."
	return ""

func _find_depot(depots: Array[RoadDepotData]) -> RoadDepotData:
	for depot: RoadDepotData in depots:
		if depot.num == target_num:
			return depot
	return null

## What the player sees for this point: its name first ("Stralsund-Knieper", "Depot Grimmen",
## "Harbour gate"), then the mode when it isn't CUSTOM ("Stralsund-Knieper · auto"). Numbers only where a name can't tell points
## apart: an interchange with several stops adds the stop's number, and a missing name falls back to
## the kind and number. `stops`, `depots` and `markers` as in resolve(), `rail_markers` for RAIL_MARKER
## points; without them, the fallback.
func label(stops: Dictionary = {}, depots: Array[RoadDepotData] = [], markers: RoadMarkerStore = null,
		rail_markers: RailMarkerStore = null) -> String:
	var text: String = display_name(stops, depots, markers, rail_markers)
	if kind == Kind.STOP:
		if service != EnumStopService.CUSTOM:
			text += " · %s" % EnumStopService.title(service).to_lower()
		elif serve_passengers:
			text += " · passengers"
	return text

## For logs and messages without catalogs at hand: the same as label() with nothing to look up.
func describe() -> String:
	return label()

## Just the name, without the mode: "Stralsund-Knieper", "Depot Grimmen", "Stop 9" (see label()).
func display_name(stops: Dictionary = {}, depots: Array[RoadDepotData] = [], markers: RoadMarkerStore = null,
		rail_markers: RailMarkerStore = null) -> String:
	match kind:
		Kind.STOP:
			var stop: AbstractStation = stops.get(target_num)
			if stop == null:
				return "Stop %d" % target_num
			var shared: bool = stop.interchange != null and stop.interchange.stops.size() > 1
			return "%s · stop %d" % [stop.get_display_name(), target_num] if shared else stop.get_display_name()
		Kind.DEPOT:
			var depot: RoadDepotData = _find_depot(depots)
			return String(depot.depot_name) if depot != null and not String(depot.depot_name).is_empty() else "Depot %d" % target_num
		Kind.MARKER:
			var marker: RoadMarkerData = markers.get_by_num(target_num) if markers != null else null
			return marker.marker_name if marker != null and not marker.marker_name.is_empty() else "Marker %d" % target_num
		Kind.RAIL_MARKER:
			var rail_marker: RailMarkerData = rail_markers.get_by_num(target_num) if rail_markers != null else null
			return rail_marker.display_name() if rail_marker != null else "Marker %d" % target_num
	return "Road %d, node %d" % [road_num, node_index]
