@icon("res://assets/icons/icon_gears_white.png")
## Passengers riding automatic routes: the one place that knows which routes are running, how
## passengers get from any interchange to any target, and who gets on and off at a stop.
##
## Published as Managers.passenger_transit by the world services. Typical use:
## - a vehicle starting a route plan registers its TransitRoute (register_route()) and unregisters it
##   when it stops; a freed vehicle drops out by itself (see network());
## - at a stop that serves passengers automatically, the vehicle calls serve_stop(): passengers who are
##   done with this vehicle get off, then those it brings closer to their target get on;
## - anyone can ask best_cost() / is_reachable() / next_hops(), e.g. passenger spawning (later) or UI.
##
## Only vehicles on automatic routes take part. Manual vehicles keep loading by explicit destination,
## because nobody knows where they will go next.
##
## The rules live in plain classes so they can be tested without a running world:
## TransitCostModel (the numbers), TransitRoute (one route), TransitNetwork (all routes and best
## costs), PassengerBoardingPolicy (get on / get off), RouteTransitBuilder (bus or tram plan -> route).
class_name PassengerTransitManager extends Node

## The set of running routes changed; costs and reachability may differ from now on.
signal network_changed()

## Registered routes: owner instance id -> {"owner": WeakRef, "route": TransitRoute}.
var _routes: Dictionary[int, Dictionary] = {}
## Built from _routes on demand; null while dirty.
var _network: TransitNetwork = null

#region Routes
## Register the route `route_owner` (normally the vehicle) is driving now, replacing any earlier one.
## A null or unusable route just unregisters the owner.
func register_route(route_owner: Object, route: TransitRoute) -> void:
	if route_owner == null:
		return
	if route == null or not route.is_usable():
		self.unregister_route(route_owner)
		return
	self._routes[route_owner.get_instance_id()] = {"owner": weakref(route_owner), "route": route}
	self._mark_changed()

## The owner stopped driving its route. Passengers still on board are not moved here: they get off
## at the vehicle's next serviced stop, or stay until the player unloads them.
func unregister_route(route_owner: Object) -> void:
	if route_owner != null and self._routes.erase(route_owner.get_instance_id()):
		self._mark_changed()

## The route `route_owner` registered, or null.
func route_of(route_owner: Object) -> TransitRoute:
	if route_owner == null:
		return null
	var entry: Dictionary = self._routes.get(route_owner.get_instance_id(), {})
	return entry.get("route")

## All routes currently counted, after dropping those whose owner is gone.
func running_routes() -> Array[TransitRoute]:
	self._drop_lost_owners()
	var result: Array[TransitRoute] = []
	for entry: Dictionary in self._routes.values():
		result.append(entry.route)
	return result

## Forget every route, e.g. when a map is unloaded.
func clear() -> void:
	if not self._routes.is_empty():
		self._routes.clear()
		self._mark_changed()
#endregion

## Register a vehicle's frozen route plan (RouteTransitBuilder makes the route; a plan with fewer
## than two passenger stops registers nothing). `position_of` resolves non-stop points for leg
## lengths; `mode` is the vehicle's domain (ROAD for buses, TRAM for trams); `capacity` what it
## carries (see RouteTransitBuilder.build()). Returns the registered route, or null.
func register_plan(vehicle: Node, plan: RoutePlan, stops: Dictionary, position_of: Callable, mode: StringName = EnumInfrDomain.ROAD, capacity: GoodsCapacity = null) -> TransitRoute:
	var route: TransitRoute = RouteTransitBuilder.build(plan, stops, position_of, mode, capacity)
	self.register_route(vehicle, route)
	return self.route_of(vehicle)

## Serve passengers where a vehicle stands on its plan: plan point `point_index`, at `stop`. Looks up
## the vehicle's registered route and the visit at that point; a vehicle without a route (fewer than
## two passenger stops) or a point that is no visit is served by nobody, which is no error.
func serve_plan_point(vehicle: Node, point_index: int, stop: AbstractStation) -> PassengerServiceResult:
	var route: TransitRoute = self.route_of(vehicle)
	var visit: int = route.visit_of_point(point_index) if route != null else -1
	if visit < 0:
		return PassengerServiceResult.new()
	return self.serve_stop(vehicle, stop, route, visit)
#endregion

#region Network queries
## The network of all running routes, rebuilt first if routes changed or an owner was freed.
## Building is cheap (no costs are solved until someone asks for a target), so callers may call
## this as often as they like.
func network() -> TransitNetwork:
	self._drop_lost_owners()
	if self._network == null:
		self._network = TransitNetwork.of(self.running_routes())
	return self._network

## Cost of the cheapest way from an interchange to a target over all running routes, changes
## included (TransitCostModel units). 0 at the target, INF when unreachable.
func best_cost(from_interchange: int, target_interchange: int) -> float:
	return self.network().best_cost(from_interchange, target_interchange)

## Whether passengers at an interchange can reach the target on running routes.
func is_reachable(from_interchange: int, target_interchange: int) -> bool:
	return self.network().is_reachable(from_interchange, target_interchange)

## The routes passengers waiting at an interchange for a target would board next, with where they
## would get off: [{"route": TransitRoute, "visit": boarding visit, "alight": visit}]. Mainly for
## UI and debugging ("why does nobody take this bus?").
func next_hops(from_interchange: int, target_interchange: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var current: TransitNetwork = self.network()
	for route: TransitRoute in current.routes:
		for visit: int in route.visit_count():
			if route.stops[visit] != from_interchange:
				continue
			if PassengerBoardingPolicy.boards(current, route, visit, target_interchange):
				var ride: Dictionary = PassengerBoardingPolicy.best_ride(current, route, visit, target_interchange)
				result.append({"route": route, "visit": visit, "alight": ride.visit})
	return result

## Whether passengers for `target` get on `route` at `visit` (see PassengerBoardingPolicy).
func boards(route: TransitRoute, visit: int, target_interchange: int) -> bool:
	return PassengerBoardingPolicy.boards(self.network(), route, visit, target_interchange)

## Whether passengers for `target` riding `route` get off at `visit` (see PassengerBoardingPolicy).
func alights(route: TransitRoute, visit: int, target_interchange: int) -> bool:
	return PassengerBoardingPolicy.alights(self.network(), route, visit, target_interchange)
#endregion

#region Serving a stop
## Let passengers off and on a vehicle standing at a stop, as its route decides. First everyone who
## is done with this vehicle gets off (at their target, or to change), then everyone the route brings
## closer to their target gets on. Moves as many as fit: a full vehicle or a full waiting room leaves
## the rest where they are, which is no error.
##
## `route` is the vehicle's registered route and `visit` its visit at this stop; the stop must belong
## to that visit's interchange. Transfers go through InventoryTransferService, so payment for completed
## trips and the reach check work exactly as for manual and explicit route actions.
func serve_stop(vehicle: Node, stop: AbstractStation, route: TransitRoute, visit: int) -> PassengerServiceResult:
	var result := PassengerServiceResult.new()
	if route == null or visit < 0 or visit >= route.visit_count():
		result.error = "This stop is not a passenger visit of the vehicle's route."
		return result
	if stop == null or stop.interchange == null or stop.interchange.num != route.stops[visit]:
		result.error = "The stop does not belong to the route's interchange."
		return result
	var vehicle_end: InventoryEndpoint = InventoryEndpoint.of_vehicle(vehicle)
	var stop_end: InventoryEndpoint = InventoryEndpoint.from_node(stop.get_inventory_view())
	result.error = InventoryTransferService.validate_access(vehicle_end, stop_end)
	if not result.error.is_empty():
		return result
	var current: TransitNetwork = self.network()
	# Off first, so seats free up for boarding and nobody who just got off is counted as waiting.
	for stack: InventoryStack in vehicle_end.inventory().stacks(true):
		if stack.destination_interchange < 0 or not PassengerBoardingPolicy.alights(current, route, visit, stack.destination_interchange):
			continue
		var off: InventoryTransferOutcome = InventoryTransferService.transfer_maximum(vehicle_end, stop_end, stack)
		if off.completes_trip:
			result.completed += roundi(off.moved)
		else:
			result.changing += roundi(off.moved)
		result.error = off.error
		if not result.error.is_empty():
			return result
	for stack: InventoryStack in stop_end.inventory().stacks(true):
		if stack.destination_interchange < 0 or not PassengerBoardingPolicy.boards(current, route, visit, stack.destination_interchange):
			continue
		var on: InventoryTransferOutcome = InventoryTransferService.transfer_maximum(stop_end, vehicle_end, stack)
		result.boarded += roundi(on.moved)
		result.error = on.error
		if not result.error.is_empty():
			return result
	return result
#endregion

#region Change tracking
func _mark_changed() -> void:
	self._network = null
	self.network_changed.emit()

## Vehicles can be freed without stopping their plan (sold, map unloaded). Their routes drop out
## here, the next time anyone looks at the network.
func _drop_lost_owners() -> void:
	var lost: Array[int] = []
	for id: int in self._routes:
		var route_owner: Object = self._routes[id].owner.get_ref()
		if route_owner == null or (route_owner is Node and not (route_owner as Node).is_inside_tree()):
			lost.append(id)
	for id: int in lost:
		self._routes.erase(id)
	if not lost.is_empty():
		self._mark_changed()
#endregion
