## All running passenger routes together, and the cheapest way from any interchange to any target.
##
## The network is a graph of interchanges. A route links every visit to every visit ahead of it: a
## passenger who boards at one can stay on to any later one. Riding costs the route's ride cost plus
## TransitCostModel.boarding_cost() for getting on (the boarding penalty and the expected wait for that
## route's next vehicle), so every change adds a boarding and a wait, and a frequent route is cheaper
## to plan with than a rare one.
##
## best_cost(from, target) is the cost of the cheapest way, changes included. It is solved per target,
## backwards from the target (Dijkstra), the first time someone asks for that target, and cached until
## the network is rebuilt. Passengers therefore store no paths: wherever they are, they ask the network
## again, which keeps them correct when routes change under them.
##
## Pure data: no nodes, vehicles or inventories. PassengerTransitManager builds and owns one, and
## rebuilds it from scratch whenever the set of running routes changes.
class_name TransitNetwork extends RefCounted

var routes: Array[TransitRoute] = []
## Interchange number -> the visits there, as [route, visit index] pairs.
var _calls: Dictionary[int, Array] = {}
## Target interchange -> {interchange number: best cost to the target}. Unreachable interchanges are
## missing, the target itself has cost 0.
var _best: Dictionary[int, Dictionary] = {}

static func of(running: Array[TransitRoute]) -> TransitNetwork:
	var network := TransitNetwork.new()
	for route: TransitRoute in running:
		network.add_route(route)
	return network

## Add a route. Unusable routes (fewer than two visits) are ignored. Clears cached costs.
func add_route(route: TransitRoute) -> void:
	if route == null or not route.is_usable():
		return
	self.routes.append(route)
	for visit: int in route.visit_count():
		var interchange: int = route.stops[visit]
		if not self._calls.has(interchange):
			self._calls[interchange] = []
		self._calls[interchange].append([route, visit])
	self._best.clear()

## Interchanges served by at least one route.
func interchanges() -> Array[int]:
	var result: Array[int] = []
	result.assign(self._calls.keys())
	return result

## Cost of the cheapest way from an interchange to a target, changes included: 0 at the target,
## INF when no chain of routes leads there.
func best_cost(from: int, target: int) -> float:
	if from == target:
		return 0.0
	if not self._best.has(target):
		self._best[target] = self._solve(target)
	return self._best[target].get(from, INF)

func is_reachable(from: int, target: int) -> bool:
	return self.best_cost(from, target) < INF

## Dijkstra backwards from the target. When an interchange X is settled with cost d, every visit at X
## is a place to get off, so every visit before it on the same route is a place to get on: its
## interchange can reach the target for d + boarding (with the wait) + the ride from there to X.
## A plain O(n²) search: there are tens of interchanges, not thousands, and no heap is needed.
func _solve(target: int) -> Dictionary:
	var cost: Dictionary = {target: 0.0}
	var settled: Dictionary = {}
	while true:
		var current: int = -1
		var current_cost: float = INF
		for interchange: int in cost:
			if not settled.has(interchange) and cost[interchange] < current_cost:
				current = interchange
				current_cost = cost[interchange]
		if current < 0:
			break
		settled[current] = true
		for call: Array in self._calls.get(current, []):
			var route: TransitRoute = call[0]
			var alight: int = call[1]
			for board: int in route.visit_count():
				var origin: int = route.stops[board]
				if origin == current or settled.has(origin):
					continue
				var ride: float = route.ride_cost(board, alight)
				if ride == INF:
					continue
				var candidate: float = current_cost + TransitCostModel.boarding_cost(route) + ride
				if candidate < cost.get(origin, INF):
					cost[origin] = candidate
	return cost
