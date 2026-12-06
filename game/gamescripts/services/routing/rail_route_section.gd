## One section of a railway train's route: from where the train stands to one route point (train routing
## step 3b, 2026-12-06). Which way the train sets off, which of the point's places it drives to, and
## the path there.
##
## A train may reverse in place before it sets off, at a stop or marker it stands at (user decision:
## trains simply reverse, no running round). Then its rear becomes its front, so the section starts at the
## rear, travelling the other way. The point may be reached in either direction of travel (rail stops
## and markers are passable both ways: RailStopPlaces.for_point()).
##
## Of all combinations the cheapest wins: path length plus RailNetworkGraph.REVERSAL_COST per reversal,
## both the one at the start and those at track ends on the way (RailRoutePath.reversals).
##
## Planning only: nothing is driven or switched here (that is step 4). validate_plan() checks a whole
## RoutePlan section by section before a train sets off (step 3c), like TramPlanExecutor.validate_plan().
class_name RailRouteSection extends RefCounted

## Whether the train reverses before setting off; `start` is then its rear.
var reverse_first: bool = false
## Where the section begins: the train's front, or its rear when reverse_first, in the direction it sets off.
var start: TrackStopPoint
## The point's place the section ends at.
var target: TrackStopPoint
var path: RailRoutePath

## The cheapest section from a train to any of `places`, or null when none can be reached.
## `front`: the train's front, travelling the way it faces. `rear`: its rear, travelling the other way,
## or null when the train may not reverse before setting off.
static func plan(graph: RailNetworkGraph, front: TrackStopPoint, rear: TrackStopPoint, places: Array[TrackStopPoint]) -> RailRouteSection:
	var best: RailRouteSection = null
	for reversed: bool in [false, true]:
		var from: TrackStopPoint = rear if reversed else front
		if from == null:
			continue
		for place: TrackStopPoint in places:
			var found: RailRoutePath = RailRoutePath.find(graph, from, place)
			if found == null:
				continue
			var section := RailRouteSection.new()
			section.reverse_first = reversed
			section.start = from
			section.target = place
			section.path = found
			# Ties keep the earlier section: setting off forwards, then places in node order first.
			if best == null or section.cost() < best.cost():
				best = section
	return best

## How many times the train turns round on this section, the one before setting off included.
func reversal_count() -> int:
	return path.reversals.size() + (1 if reverse_first else 0)

## What the section costs when sections are compared: metres to drive plus REVERSAL_COST per reversal.
func cost() -> float:
	return path.length + reversal_count() * RailNetworkGraph.REVERSAL_COST

func _to_string() -> String:
	return "%s%s → %s, %.0f m, %d reversals" % ["reverse, " if reverse_first else "", start, target, path.length, reversal_count()]


#region Plan validation
## Why `plan` cannot run on the railway `graph`, or "" when it can: every point a rail stop or rail
## marker on track, a section from each to the next (and back to the first when repeating), valid
## service at each point. A train may reverse at every point, so each point counts in both directions.
static func validate_plan(plan: RoutePlan, graph: RailNetworkGraph, stops: Dictionary, tracks: AbstractInfrLineStore,
		markers: RailMarkerStore, capacity: GoodsCapacity) -> String:
	if plan.points.size() < 2:
		return "Add at least two route points."
	var first: Array[TrackStopPoint] = []
	var previous: Array[TrackStopPoint] = []
	for index: int in range(plan.points.size()):
		var point: RoutePoint = plan.points[index]
		if point == null:
			return "Point %d is missing." % (index + 1)
		var problem: String = RailRouteSection._point_problem(point, stops, markers)
		if not problem.is_empty():
			return "Point %d: %s" % [index + 1, problem]
		var places: Array[TrackStopPoint] = RailStopPlaces.for_point(point, stops, tracks, markers)
		if places.is_empty():
			return "Point %d: %s is not on rail track." % [index + 1, point.display_name(stops, [], null, markers)]
		if index == 0:
			first = places
		elif not RailRouteSection._connected(graph, previous, places):
			return "No rail path from point %d to point %d." % [index, index + 1]
		# Every point, as for road plans: a marker with load actions is refused there.
		var error: String = RoutePlan.validate_point_service(point, stops, GameTypes.resource_types, capacity)
		if not error.is_empty():
			return "Point %d: %s" % [index + 1, error]
		previous = places
	if plan.repeat_route and not RailRouteSection._connected(graph, previous, first):
		return "No rail path from point %d back to point 1." % plan.points.size()
	return ""

## Why a point is no rail stop or marker that exists, or "".
static func _point_problem(point: RoutePoint, stops: Dictionary, markers: RailMarkerStore) -> String:
	match point.kind:
		RoutePoint.Kind.STOP:
			var stop: AbstractStation = stops.get(point.target_num)
			if stop == null:
				return "the stop no longer exists."
			if not stop is RailStationData:
				return "trains can only visit rail stops and rail markers."
			return ""
		RoutePoint.Kind.RAIL_MARKER:
			if markers == null or markers.get_by_num(point.target_num) == null:
				return "the marker no longer exists."
			return ""
	return "trains can only visit rail stops and rail markers."

## Whether a train standing at a point with places `from` can reach one with places `to`. `from` holds
## both directions of one spot, so trying each as the front covers reversing there too.
static func _connected(graph: RailNetworkGraph, from: Array[TrackStopPoint], to: Array[TrackStopPoint]) -> bool:
	for start: TrackStopPoint in from:
		if RailRouteSection.plan(graph, start, null, to) != null:
			return true
	return false
#endregion
