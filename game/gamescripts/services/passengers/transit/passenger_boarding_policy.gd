## When passengers get on and off a vehicle on a route. Pure rules over a TransitNetwork: no
## inventories are touched here (PassengerTransitManager.serve_stop() does the moving).
##
## A passenger group is only "people at interchange S who want to reach T". Nothing about their past
## is stored, so both decisions are made again at every visit, from the network as it is now.
##
## Boarding, at visit v of route R, interchange S:
## - the ride must make strict progress: get off at some later visit S' where the best remaining cost
##   is lower than here. This alone rules out riding in circles, whatever the slack;
## - boarding + ride to S' + best(S' -> T) must be within TransitCostModel.SLACK of best(S -> T), so
##   any nearly-best ride is taken, not only the single best one. Boarding is BOARDING_COST alone,
##   without a wait: the vehicle is already here. best(S -> T) does include the wait for whatever is
##   best on paper, so a good ride that is here is taken rather than waited out.
##
## Getting off, at visit v of route R, interchange S:
## - always at the target;
## - when the route makes no more progress towards the target (passengers wait there for another
##   route; this is also what happens when a route they relied on stopped running);
## - when changing here is clearly better: best(S -> T) with slack is still below staying on. With the
##   same slack on both sides a group that gets off never gets straight back on the same vehicle.
class_name PassengerBoardingPolicy extends RefCounted

## The best place to get off when riding on from `visit`: {"visit": index or -1, "cost": ride +
## best remaining cost from there, without boarding}. Only visits with strict progress count.
static func best_ride(network: TransitNetwork, route: TransitRoute, visit: int, target: int) -> Dictionary:
	var best: Dictionary = {"visit": -1, "cost": INF}
	var here_cost: float = network.best_cost(route.stops[visit], target)
	for later: int in route.ahead(visit):
		var remaining: float = network.best_cost(route.stops[later], target)
		if remaining >= here_cost:
			continue # No progress: getting off there is no closer than here.
		var cost: float = route.ride_cost(visit, later) + remaining
		if cost < best.cost:
			best = {"visit": later, "cost": cost}
	return best

## Whether passengers for `target`, waiting where the route stands at `visit`, get on.
static func boards(network: TransitNetwork, route: TransitRoute, visit: int, target: int) -> bool:
	var here: int = route.stops[visit]
	if here == target:
		return false
	var ride: Dictionary = best_ride(network, route, visit, target)
	if ride.visit < 0:
		return false
	var best_here: float = network.best_cost(here, target)
	return TransitCostModel.BOARDING_COST + ride.cost <= best_here * (1.0 + TransitCostModel.SLACK) + TransitCostModel.EPSILON

## Whether passengers for `target`, riding on the route, get off at `visit`.
static func alights(network: TransitNetwork, route: TransitRoute, visit: int, target: int) -> bool:
	var here: int = route.stops[visit]
	if here == target:
		return true
	var ride: Dictionary = best_ride(network, route, visit, target)
	if ride.visit < 0:
		return true
	var best_here: float = network.best_cost(here, target)
	return best_here * (1.0 + TransitCostModel.SLACK) + TransitCostModel.EPSILON < ride.cost
