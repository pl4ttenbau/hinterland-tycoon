## One running route as passengers see it: the interchanges it serves in visiting order, how far it
## rides between them and with which mode. Nothing about roads, tracks or the vehicle itself.
##
## Translated once from a vehicle's own route plan (RouteTransitBuilder for bus and tram routes;
## railway timetables get their own translator when they exist), registered with PassengerTransitManager
## while the vehicle drives the plan, and thrown away when it stops.
##
## Visits, not interchanges: a route may serve the same interchange twice (out and back on one road),
## and each visit has its own position in the order. Only stops where the vehicle serves passengers
## automatically are visits; depots, markers and stops with only manual actions just add distance.
##
## A circular route (a plan that repeats) continues from its last visit to its first; passengers on
## it look ahead at most one full loop. A route that does not repeat ends at its last visit.
##
## Since lines step 6a a route stands either for one vehicle's own plan or for a whole line
## (line_num > 0), shared by all its vehicles and counted even while no vehicle runs on it: the
## player may still put one on, or drive it by hand. How often a vehicle comes is in `headway`
## (step 6b, see TransitHeadway).
class_name TransitRoute extends RefCounted

## Infrastructure domain of the vehicles driving it (EnumInfrDomain), for TransitCostModel.
var mode: StringName = EnumInfrDomain.ROAD
## Whether the route starts over after its last visit.
var circular: bool = false
## Interchange number of each visit, in visiting order.
var stops: Array[int] = []
## For a route built from a plan: plan point index -> visit index, so the vehicle executing the plan
## can tell where in this route it stands.
var point_visits: Dictionary[int, int] = {}
## Metres from visit i to visit i + 1. A circular route has one more section, from the last visit back
## to the first (see close()).
var _sections: Array[float] = []
## Metres driven before the first visit; on a circular route they belong to the closing section.
var _lead: float = 0.0

## The line this route stands for (TransitLine.num), or 0 for one vehicle's own route.
var line_num: int = 0
## Vehicles running it right now: 1 for a vehicle's own route, 0 or more for a line.
var vehicles: int = 1
## Seconds of world time (GameClock.world_seconds) between two vehicles calling at a stop, so the
## average wait is half of it. INF while no vehicle runs it: a line nobody serves yet. 0 means not
## known, and waiting is then not priced (routes made by hand in tests). PassengerTransitManager sets
## it when it builds the network (TransitHeadway); TransitCostModel.wait_cost() prices it (step 6c).
var headway: float = 0.0

static func of(route_mode: StringName, is_circular: bool) -> TransitRoute:
	var route := TransitRoute.new()
	route.mode = route_mode
	route.circular = is_circular
	return route

#region Building
## Append a visit. `metres` is the distance driven since the previous visit, or since the start of
## the plan for the first one. `point_index` is the plan point it came from, -1 if none.
func add_visit(interchange_num: int, metres: float, point_index: int = -1) -> void:
	if self.stops.is_empty():
		self._lead = metres
	else:
		self._sections.append(metres)
	if point_index >= 0:
		self.point_visits[point_index] = self.stops.size()
	self.stops.append(interchange_num)

## Finish the route. `metres_after_last` is the distance driven after the last visit until the plan
## ends; on a circular route it and the lead before the first visit form the section from the last visit
## back to the first. Call once, after the last add_visit().
func close(metres_after_last: float) -> void:
	if self.circular and not self.stops.is_empty():
		self._sections.append(metres_after_last + self._lead)
#endregion

#region Queries
func visit_count() -> int:
	return self.stops.size()

## Whether passengers can use it at all: it needs two visits to carry anyone anywhere.
func is_usable() -> bool:
	return self.stops.size() >= 2

## The visit at a plan point, or -1 if that point is no visit.
func visit_of_point(point_index: int) -> int:
	return self.point_visits.get(point_index, -1)

## The visits reachable from `visit` without passing it again, nearest first: the rest of the route,
## or on a circular route everything up to one full loop.
func ahead(visit: int) -> Array[int]:
	var result: Array[int] = []
	var count: int = self.stops.size()
	if self.circular:
		for step: int in range(1, count):
			result.append((visit + step) % count)
	else:
		for later: int in range(visit + 1, count):
			result.append(later)
	return result

## Metres ridden from one visit to a later one (on a circular route, wrapping round). INF when `to`
## does not lie ahead of `from`.
func ride_metres(from: int, to: int) -> float:
	var count: int = self.stops.size()
	if from == to or from < 0 or to < 0 or from >= count or to >= count:
		return INF
	if not self.circular and to < from:
		return INF
	var metres: float = 0.0
	var visit: int = from
	while visit != to:
		if visit >= self._sections.size():
			return INF # Not closed: no section back to the start.
		metres += self._sections[visit]
		visit = (visit + 1) % count
	return metres

## The cost of riding from one visit to a later one, without boarding (TransitCostModel).
func ride_cost(from: int, to: int) -> float:
	return self.ride_metres(from, to) * TransitCostModel.mode_factor(self.mode)

## Metres of one pass over the route: every section between visits, on a circular route including the
## way back to the first visit (one full lap). Distance driven before the first visit of a route
## that does not repeat is left out, as nobody rides it.
func lap_metres() -> float:
	var metres: float = 0.0
	for section: float in self._sections:
		metres += section
	return metres
#endregion

func _to_string() -> String:
	var line_text: String = " line %d" % self.line_num if self.line_num > 0 else ""
	return "TransitRoute(%s%s%s %s)" % [self.mode, line_text, " circular" if self.circular else "", str(self.stops)]
