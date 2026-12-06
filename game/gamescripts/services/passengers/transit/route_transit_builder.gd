## Turns a vehicle's route plan (RoutePlan) into the TransitRoute passengers plan with. Used for bus
## plans (mode ROAD) and tram plans (mode TRAM): both visit road stops, so only the mode differs, which
## TransitCostModel prices. Was RoadTransitRouteBuilder until tram routes step 5 (2026-11-27).
##
## Visits are the plan's STOP points that serve passengers automatically (StopServiceRules
## .serves_passengers(): the checkbox on CUSTOM points, every interchange stop on AUTO points of a
## passenger vehicle) and belong to an interchange; passengers know interchanges, not physical stops.
## Every other point (depots, markers, stops with manual actions only) still adds the distance driven
## through it.
##
## Distances are straight lines between consecutive points. Real road paths are longer, but by roughly
## the same factor for every section, and the cost only has to rank ways against each other. Measuring each
## section with the road pathfinder is a possible refinement; it needs the vehicle's road network and makes
## starting a route slower.
class_name RouteTransitBuilder extends RefCounted

## The route for `plan`, or null when it has fewer than two passenger visits (useless to passengers).
## `stops` maps stop numbers to stops (InterchangesLoader.stops_by_num). `position_of` resolves
## a non-stop point to a world position (Vector3.INF when it cannot), so this class needs no road data.
## `mode` is the vehicles' infrastructure domain (EnumInfrDomain.ROAD for buses, TRAM for trams).
## `capacity` is what the vehicle carries: AUTO points serve passengers only for passenger vehicles.
static func build(plan: RoutePlan, stops: Dictionary, position_of: Callable, mode: StringName = EnumInfrDomain.ROAD, capacity: GoodsCapacity = null) -> TransitRoute:
	if plan == null:
		return null
	var route := TransitRoute.of(mode, plan.repeat_route)
	var first: Vector3 = Vector3.INF
	var previous: Vector3 = Vector3.INF
	var metres: float = 0.0
	for index: int in plan.points.size():
		var point: RoutePoint = plan.points[index]
		var position: Vector3 = RouteTransitBuilder._position(point, stops, position_of)
		if position == Vector3.INF:
			continue # Unresolvable point: it adds no distance, the next section is measured past it.
		if previous != Vector3.INF:
			metres += previous.distance_to(position)
		else:
			first = position
		previous = position
		var interchange: int = RouteTransitBuilder.passenger_interchange(point, stops, capacity)
		if interchange >= 0:
			route.add_visit(interchange, metres, index)
			metres = 0.0
	# A repeating plan drives from its last point back to its first before starting over.
	if plan.repeat_route and first != Vector3.INF:
		metres += previous.distance_to(first)
	route.close(metres)
	return route if route.is_usable() else null

## The interchange a point serves passengers at, or -1 when it is no passenger visit.
static func passenger_interchange(point: RoutePoint, stops: Dictionary, capacity: GoodsCapacity = null) -> int:
	if not StopServiceRules.serves_passengers(point, stops, capacity):
		return -1
	return RouteTransitBuilder.stop_interchange(point, stops)

## The interchange of a STOP point's stop, whether or not it serves passengers; -1 for other points
## and for stops without an interchange.
static func stop_interchange(point: RoutePoint, stops: Dictionary) -> int:
	if point == null or point.kind != RoutePoint.Kind.STOP:
		return -1
	var stop: AbstractStation = stops.get(point.target_num)
	return stop.interchange.num if stop != null and stop.interchange != null else -1

static func _position(point: RoutePoint, stops: Dictionary, position_of: Callable) -> Vector3:
	if point == null:
		return Vector3.INF
	if point.kind == RoutePoint.Kind.STOP:
		var stop: AbstractStation = stops.get(point.target_num)
		return stop.position if stop != null else Vector3.INF
	return position_of.call(point) if position_of.is_valid() else Vector3.INF
