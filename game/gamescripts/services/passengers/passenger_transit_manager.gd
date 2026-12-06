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
## Lines (lines plan step 6a): passengers plan with one route per line of the session (LineStore),
## built from the line's own plan, not one per vehicle on it. Three buses on a line are one way to
## travel that comes three times as often (headway, step 6b), not three ways. A line counts even
## while no vehicle runs on it: the player has promised that connection and may put a vehicle on it or
## drive it by hand. Vehicles still register their own routes, which tell where they stand when they
## serve a stop; for the network only the routes of vehicles on no line count.
##
## The rules live in plain classes so they can be tested without a running world:
## TransitCostModel (the numbers), TransitRoute (one route), TransitNetwork (all routes and best
## costs), PassengerBoardingPolicy (get on / get off), RouteTransitBuilder (bus or tram plan -> route),
## TransitHeadway (how often a vehicle comes).
class_name PassengerTransitManager extends Node

## The set of running routes changed; costs and reachability may differ from now on.
signal network_changed()

## Registered routes: owner instance id -> {"owner": WeakRef, "route": TransitRoute}.
var _routes: Dictionary[int, Dictionary] = {}
## Built from _routes and the lines on demand; null while dirty.
var _network: TransitNetwork = null
## The same without lines that have no vehicle (running_network()); null while dirty.
var _running_network: TransitNetwork = null

## How far a line's headway may move from the one the network was built with before the network is
## rebuilt (lines plan 6d), as a fraction: 0.2 = 20 %. LineSpacing measures a new lap every round and
## smooths it, so the headway creeps all the time; rebuilding for every small step would throw away
## the cached best costs again and again and let passengers' choices flicker between near-equal
## ways. A real change (a bus stuck behind a tractor for a while, or the first measured lap replacing
## the estimate) is well beyond 20 %.
const HEADWAY_DRIFT: float = 0.2

## The session's lines. Null means Managers.lines (the game); tests set their own store.
var lines: LineStore = null
## Stops by number (stops_by_num) for building line routes. Null means Managers.interchanges; tests
## set their own Dictionary.
var stops: Variant = null
## The store whose signals this manager listens to, so a store swapped between sessions (or by a
## test) is noticed and the old one let go.
var _watched_lines: LineStore = null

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

## Every vehicle's registered own route, after dropping those whose owner is gone. Vehicles on a line
## are included here; what passengers plan with is network_routes().
func running_routes() -> Array[TransitRoute]:
	self._drop_lost_owners()
	var result: Array[TransitRoute] = []
	for entry: Dictionary in self._routes.values():
		result.append(entry.route)
	return result

## Something the network is built from changed where the manager can't see it, e.g. a vehicle joined
## or left a line (LineAssignment): rebuild before the next question.
func invalidate() -> void:
	self._mark_changed()

## Forget every route, e.g. when a map is unloaded.
func clear() -> void:
	if not self._routes.is_empty():
		self._routes.clear()
		self._mark_changed()
#endregion

## Register a vehicle's frozen route plan (RouteTransitBuilder makes the route; a plan with fewer
## than two passenger stops registers nothing). `position_of` resolves non-stop points for section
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
## The network of all lines and running routes, rebuilt first if routes or lines changed or an owner
## was freed. Building is cheap (no costs are solved until someone asks for a target), so callers may
## call this as often as they like.
func network() -> TransitNetwork:
	self._watch_lines()
	self._drop_lost_owners()
	# Laps are measured without telling anyone (LineSpacing), so look here whether a line now runs
	# clearly more or less often than the network thinks. Rebuilt quietly, without network_changed,
	# as in _watch_lines(): listeners may call network() again.
	if self._network != null and self._headways_drifted():
		self._network = null
	if self._network == null:
		self._network = TransitNetwork.of(self.network_routes())
		self._running_network = null
	return self._network

## The network without lines that have no vehicle: what is actually running now. Compared with
## network() it tells which passengers depend on an empty line (PassengerPatience.protected()).
## Rebuilt whenever network() is.
func running_network() -> TransitNetwork:
	var full: TransitNetwork = self.network()
	if self._running_network == null:
		var running: Array[TransitRoute] = []
		for route: TransitRoute in full.routes:
			if route.line_num <= 0 or route.vehicles > 0:
				running.append(route)
		self._running_network = TransitNetwork.of(running)
	return self._running_network

## What passengers plan with: one route per line (shared by its vehicles, and counted with none),
## then the own route of every running vehicle that is on no line. Each carries its vehicle count and
## headway (TransitHeadway). Built fresh on every call; network() keeps the result.
func network_routes() -> Array[TransitRoute]:
	self._drop_lost_owners()
	var store: LineStore = self._line_store()
	# Line number -> the running vehicles on it, collected from the registrations: a vehicle on a line
	# that is not driving does not come, so it does not count for the headway.
	var riders: Dictionary[int, Array] = {}
	var own_routes: Array[TransitRoute] = []
	for entry: Dictionary in self._routes.values():
		var route_owner: Object = entry.owner.get_ref()
		var num: int = self._line_num_of(route_owner, store)
		if num > 0:
			if not riders.has(num):
				riders[num] = []
			riders[num].append(route_owner)
		else:
			var route: TransitRoute = entry.route
			route.vehicles = 1
			route.headway = TransitHeadway.of(route, 1)
			own_routes.append(route)
	var result: Array[TransitRoute] = []
	if store != null:
		for line: TransitLine in store.get_all():
			var line_route: TransitRoute = self._line_route(line, riders.get(line.num, []))
			if line_route != null:
				result.append(line_route)
	result.append_array(own_routes)
	return result

## The network route of the line passengers waiting for it would take, or null (no such line, or its
## plan has fewer than two passenger stops).
func line_route(line_num: int) -> TransitRoute:
	for route: TransitRoute in self.network().routes:
		if route.line_num == line_num:
			return route
	return null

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

#region Lines
## The route passengers see for `line`, run by `riders` (its running vehicles, may be empty): built
## from the line's own plan, so it exists before any vehicle drives it. What counts as a passenger
## stop depends on what the vehicles carry (StopServiceRules: AUTO points serve passengers only for
## passenger vehicles), so a rider's capacity is used; a line without riders assumes passengers.
func _line_route(line: TransitLine, riders: Array) -> TransitRoute:
	if line == null or line.plan == null:
		return null
	var capacity: GoodsCapacity = null
	for rider: Object in riders:
		capacity = RouteTransferService.capacity_of(rider as Node)
		if capacity != null:
			break
	var by_num: Dictionary = self._stops_by_num()
	var route: TransitRoute = RouteTransitBuilder.build(line.plan, by_num, _position_resolver(line.mode, by_num), line.mode, capacity)
	if route == null:
		return null
	route.line_num = line.num
	route.vehicles = riders.size()
	route.headway = TransitHeadway.of(route, riders.size(), line.lap_seconds)
	return route

## Whether some line's headway, from its current lap time, is more than HEADWAY_DRIFT away from the
## one its route in the network was built with. Lines are few (tens), so asking at every network()
## call is cheap. A line that went away is no drift: its removal has already marked the network.
func _headways_drifted() -> bool:
	var store: LineStore = self._line_store()
	if store == null:
		return false
	for route: TransitRoute in self._network.routes:
		if route.line_num <= 0:
			continue
		var line: TransitLine = store.get_by_num(route.line_num)
		if line == null:
			continue
		var now: float = TransitHeadway.of(route, route.vehicles, line.lap_seconds)
		if TransitHeadway.drifted(route.headway, now, HEADWAY_DRIFT):
			return true
	return false

## How a line of `mode` finds where its non-stop points (depots, markers) are, for section lengths. Road
## points resolve on the road network as the bus executor does it, rail markers on the railway as the
## train executor does; tram plans only measure between their stops, as the tram executor does.
static func _position_resolver(mode: StringName, by_num: Dictionary) -> Callable:
	if mode == EnumInfrDomain.ROAD:
		return func(point: RoutePoint) -> Vector3: return RoadPlanExecutor.point_position(point, by_num)
	if mode == EnumInfrDomain.RAIL:
		return func(point: RoutePoint) -> Vector3: return TrainPlanExecutor.point_position(point, by_num)
	return func(_point: RoutePoint) -> Vector3: return Vector3.INF

## The number of the stored line `route_owner` runs on, or 0 (no line, a removed line, or no store).
static func _line_num_of(route_owner: Object, store: LineStore) -> int:
	if route_owner == null or store == null:
		return 0
	var num: Variant = route_owner.get("line_num")
	return num if num is int and num > 0 and store.get_by_num(num) != null else 0

func _line_store() -> LineStore:
	return self.lines if self.lines != null else Managers.lines

func _stops_by_num() -> Dictionary:
	if self.stops is Dictionary:
		return self.stops
	return Managers.interchanges.stops_by_num if is_instance_valid(Managers.interchanges) else {}

## Listen to the current line store: a line added, removed, renamed or given a new route changes the
## network. A new session (or a test) brings a new store; the old one is let go and the network
## rebuilt. No network_changed here: this runs inside network(), and listeners may call it again.
func _watch_lines() -> void:
	var store: LineStore = self._line_store()
	if store == self._watched_lines:
		return
	if self._watched_lines != null:
		for heard: Signal in [self._watched_lines.line_added, self._watched_lines.line_removed, self._watched_lines.line_changed]:
			if heard.is_connected(self._on_line_changed):
				heard.disconnect(self._on_line_changed)
	self._watched_lines = store
	if store != null:
		store.line_added.connect(self._on_line_changed)
		store.line_removed.connect(self._on_line_changed)
		store.line_changed.connect(self._on_line_changed)
	self._network = null

func _on_line_changed(_line: TransitLine) -> void:
	self._mark_changed()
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
