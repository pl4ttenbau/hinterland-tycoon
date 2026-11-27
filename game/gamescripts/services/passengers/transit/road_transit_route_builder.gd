## Turns a bus route plan (RoadRoutePlan) into the TransitRoute passengers plan with.
##
## Visits are the plan's STOP points that serve passengers automatically (RoadRoutePoint
## .serve_passengers) and belong to an interchange; passengers know interchanges, not physical stops.
## Every other point (depots, markers, stops with manual actions only) still adds the distance driven
## through it.
##
## Distances are straight lines between consecutive points. Real road paths are longer, but by roughly
## the same factor for every leg, and the cost only has to rank ways against each other. Measuring each
## leg with the road pathfinder is a possible refinement; it needs the vehicle's road network and makes
## starting a route slower.
class_name RoadTransitRouteBuilder extends RefCounted

## The route for `plan`, or null when it has fewer than two passenger visits (useless to passengers).
## `stops` maps stop numbers to stops (InterchangesLoader.stops_by_num). `position_of` resolves
## a non-stop point to a world position (Vector3.INF when it cannot), so this class needs no road data.
static func build(plan: RoadRoutePlan, stops: Dictionary, position_of: Callable) -> TransitRoute:
	if plan == null:
		return null
	var route := TransitRoute.of(EnumInfrDomain.ROAD, plan.repeat_route)
	var first: Vector3 = Vector3.INF
	var previous: Vector3 = Vector3.INF
	var metres: float = 0.0
	for index: int in plan.points.size():
		var point: RoadRoutePoint = plan.points[index]
		var position: Vector3 = RoadTransitRouteBuilder._position(point, stops, position_of)
		if position == Vector3.INF:
			continue # Unresolvable point: it adds no distance, the next leg is measured past it.
		if previous != Vector3.INF:
			metres += previous.distance_to(position)
		else:
			first = position
		previous = position
		var interchange: int = RoadTransitRouteBuilder.passenger_interchange(point, stops)
		if interchange >= 0:
			route.add_visit(interchange, metres, index)
			metres = 0.0
	# A repeating plan drives from its last point back to its first before starting over.
	if plan.repeat_route and first != Vector3.INF:
		metres += previous.distance_to(first)
	route.close(metres)
	return route if route.is_usable() else null

## The interchange a point serves passengers at, or -1 when it is no passenger visit.
static func passenger_interchange(point: RoadRoutePoint, stops: Dictionary) -> int:
	if point == null or not point.serve_passengers:
		return -1
	return RoadTransitRouteBuilder.stop_interchange(point, stops)

## The interchange of a STOP point's stop, whether or not it serves passengers; -1 for other points
## and for stops without an interchange.
static func stop_interchange(point: RoadRoutePoint, stops: Dictionary) -> int:
	if point == null or point.kind != RoadRoutePoint.Kind.STOP:
		return -1
	var stop: AbstractStation = stops.get(point.target_num)
	return stop.interchange.num if stop != null and stop.interchange != null else -1

static func _position(point: RoadRoutePoint, stops: Dictionary, position_of: Callable) -> Vector3:
	if point == null:
		return Vector3.INF
	if point.kind == RoadRoutePoint.Kind.STOP:
		var stop: AbstractStation = stops.get(point.target_num)
		return stop.position if stop != null else Vector3.INF
	return position_of.call(point) if position_of.is_valid() else Vector3.INF
