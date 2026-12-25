## Passengers on automatic routes, without a running world: one route (TransitRoute), the network
## of all routes and its best costs (TransitNetwork), get-on / get-off rules (PassengerBoardingPolicy),
## the bus plan adapter (RouteTransitBuilder), route registration (PassengerTransitManager), one route
## per line (lines plan 6a), how often a vehicle comes (TransitHeadway, 6b) and what waiting for it
## costs (6c). Routes made by hand here have no headway (0), so their waits cost nothing.
## Serving real stops with real vehicles is tested in road_route_transfer_suite.gd.
##
## Costs below follow TransitCostModel: bus 1.0, tram 0.9, rail 0.8 per metre, 250 per boarding,
## 15 % slack, 10 per second of waiting (half the headway), an empty line waited for as if hourly. If those numbers are retuned, the expected values here change with them.
extends RefCounted

var tree: SceneTree
var passed: int = 0
var failures: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	for test: Callable in [test_route, test_network, test_mode_priority, test_policy, test_policy_changes, test_builder, test_manager, test_headway, test_line_routes, test_waiting, test_headway_drift, test_patience]:
		if test.call() != true:
			check(false, "%s aborted" % test.get_method())
	print("Passenger transit tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

## A route through `stops` (interchange numbers), `sections[i]` metres from visit i to i + 1. A circular
## route takes one more section, from the last visit back to the first.
func line(mode: StringName, circular: bool, stops: Array[int], sections: Array[float]) -> TransitRoute:
	var route := TransitRoute.of(mode, circular)
	for index: int in stops.size():
		route.add_visit(stops[index], 0.0 if index == 0 else sections[index - 1])
	route.close(sections[stops.size() - 1] if circular and sections.size() >= stops.size() else 0.0)
	return route

func bus(stops: Array[int], sections: Array[float]) -> TransitRoute:
	return line(EnumInfrDomain.ROAD, false, stops, sections)

## Costs are sums of floats; compare with a small margin. (Arrays are compared as text with str(),
## which ignores whether an array is typed.)
func near(a: float, b: float) -> bool:
	return absf(a - b) < 0.01

func test_route() -> bool:
	var open := bus([1, 2, 3], [100.0, 200.0])
	check(str(open.ahead(0)) == "[1, 2]" and open.ahead(2).is_empty(), "A route that does not repeat ends at its last visit")
	check(near(open.ride_metres(0, 2), 300.0) and open.ride_metres(2, 0) == INF and open.ride_metres(1, 1) == INF,
		"Riding adds up the sections, and only forwards")
	var loop := line(EnumInfrDomain.ROAD, true, [1, 2, 3], [100.0, 200.0, 300.0])
	check(str(loop.ahead(2)) == "[0, 1]", "A circular route looks ahead one full loop, nearest first")
	check(near(loop.ride_metres(2, 1), 400.0) and near(loop.ride_metres(1, 0), 500.0), "A circular route wraps round through its closing section")
	var rail := line(EnumInfrDomain.RAIL, false, [1, 2], [100.0])
	check(near(rail.ride_cost(0, 1), 80.0) and near(open.ride_cost(0, 1), 100.0), "Riding cost is metres times the mode factor")
	check(not bus([1], []).is_usable(), "A route with one visit carries nobody anywhere")
	check(near(open.lap_metres(), 300.0) and near(loop.lap_metres(), 600.0),
		"A lap is every section, on a circular route including the way back")
	return true

func test_network() -> bool:
	var network := TransitNetwork.of([bus([1, 2, 3], [100.0, 200.0])])
	check(near(network.best_cost(1, 3), 550.0) and near(network.best_cost(2, 3), 450.0),
		"Best cost: one boarding plus the ride (250 + 300 from the first stop)")
	check(network.best_cost(3, 3) == 0.0 and network.best_cost(3, 1) == INF and not network.is_reachable(3, 1),
		"Nothing to pay at the target; a one-way route leads nowhere back")
	var changing := TransitNetwork.of([bus([1, 2], [100.0]), bus([2, 3], [200.0])])
	check(near(changing.best_cost(1, 3), 800.0), "A change costs a second boarding: 250 + 100 + 250 + 200")
	check(changing.interchanges().size() == 3, "The network knows every served interchange")
	check(TransitNetwork.of([bus([1], [])]).routes.is_empty(), "Unusable routes are left out")
	return true

## Rail > tram > bus by weight, not by strict order: rail wins when it is roughly as long, the bus
## wins when the train makes a big detour.
func test_mode_priority() -> bool:
	var rail := line(EnumInfrDomain.RAIL, false, [1, 3], [1000.0])
	var tram := line(EnumInfrDomain.TRAM, false, [1, 3], [1000.0])
	check(near(TransitNetwork.of([bus([1, 3], [1000.0]), rail]).best_cost(1, 3), 1050.0),
		"Same distance: the train is cheaper than the bus (250 + 800 against 250 + 1000)")
	check(near(TransitNetwork.of([bus([1, 3], [1000.0]), tram]).best_cost(1, 3), 1150.0), "Same distance: the tram beats the bus")
	var detour := line(EnumInfrDomain.RAIL, false, [1, 3], [2000.0])
	check(near(TransitNetwork.of([bus([1, 3], [1000.0]), detour]).best_cost(1, 3), 1250.0),
		"Twice the distance: the bus wins over the train detour")
	return true

func test_policy() -> bool:
	var route := bus([1, 2, 3], [100.0, 200.0])
	var network := TransitNetwork.of([route])
	check(PassengerBoardingPolicy.boards(network, route, 0, 3) and PassengerBoardingPolicy.boards(network, route, 0, 2),
		"Passengers board for any later stop on the route")
	check(not PassengerBoardingPolicy.boards(network, route, 1, 1), "Nobody boards a route that does not lead to their target")
	check(not PassengerBoardingPolicy.boards(network, route, 2, 3), "Nobody boards at their own target")
	check(not PassengerBoardingPolicy.alights(network, route, 1, 3) and PassengerBoardingPolicy.alights(network, route, 2, 3)
		and PassengerBoardingPolicy.alights(network, route, 1, 2), "Passengers stay on until their target")

	# Slack: two slower direct buses next to the fastest one (best 1250, slack up to 1437.5).
	var fast := bus([1, 3], [1000.0])
	var slower := bus([1, 3], [1100.0])
	var slow := bus([1, 3], [1300.0])
	var choice := TransitNetwork.of([fast, slower, slow])
	check(PassengerBoardingPolicy.boards(choice, fast, 0, 3) and PassengerBoardingPolicy.boards(choice, slower, 0, 3),
		"A nearly-best ride is good enough (1350 within 15 % of 1250)")
	check(not PassengerBoardingPolicy.boards(choice, slow, 0, 3), "A clearly worse ride is not taken (1550)")

	# A circular route takes passengers on round its end.
	var loop := line(EnumInfrDomain.ROAD, true, [1, 2, 3], [100.0, 100.0, 100.0])
	var round_trip := TransitNetwork.of([loop])
	check(near(round_trip.best_cost(2, 1), 450.0) and PassengerBoardingPolicy.boards(round_trip, loop, 1, 1),
		"On a circular route passengers ride on past the last stop to an earlier one")
	check(PassengerBoardingPolicy.best_ride(round_trip, loop, 1, 1).visit == 0, "and get off where the route reaches their target")
	return true

## A long route with a shortcut by changing: passengers board the long one, change at the
## interchange where the shortcut starts, and never get straight back on.
func test_policy_changes() -> bool:
	var long := bus([1, 2, 4], [100.0, 2000.0])
	var shortcut := bus([2, 4], [300.0])
	var network := TransitNetwork.of([long, shortcut])
	check(near(network.best_cost(2, 4), 550.0) and near(network.best_cost(1, 4), 900.0),
		"Best way from 1: long route to 2, then the shortcut (250 + 100 + 250 + 300)")
	check(PassengerBoardingPolicy.boards(network, long, 0, 4), "Passengers for 4 board the long route at 1")
	check(PassengerBoardingPolicy.best_ride(network, long, 0, 4).visit == 1, "They plan to get off at 2")
	check(PassengerBoardingPolicy.alights(network, long, 1, 4), "At 2 changing is clearly better than riding the detour")
	check(not PassengerBoardingPolicy.boards(network, long, 1, 4), "and those who got off do not board the same vehicle again")
	check(PassengerBoardingPolicy.boards(network, shortcut, 0, 4), "They take the shortcut instead")
	var without_shortcut := TransitNetwork.of([long])
	check(not PassengerBoardingPolicy.alights(without_shortcut, long, 1, 4), "Without the shortcut they stay on the long route")
	return true

## Bus plans: only stops that serve passengers and belong to an interchange are visits; everything
## else adds distance. A repeating plan closes the loop back to its first point.
func test_builder() -> bool:
	var stops: Dictionary = {
		10: station(10, 100, Vector3.ZERO),
		11: station(11, -1, Vector3(0, 0, -50)),
		12: station(12, 120, Vector3(0, 0, -100)),
		13: station(13, 130, Vector3(30, 0, -100)),
	}
	var plan := RoutePlan.new()
	plan.points = [stop_point(10, true), stop_point(11, true), stop_point(12, true), depot_point(), stop_point(13, false)]
	plan.repeat_route = true
	var depot_at := func(point: RoutePoint) -> Vector3:
		return Vector3(0, 0, -120) if point.kind == RoutePoint.Kind.DEPOT else Vector3.INF
	var route: TransitRoute = RouteTransitBuilder.build(plan, stops, depot_at)
	check(route != null and str(route.stops) == "[100, 120]" and route.circular and route.mode == EnumInfrDomain.ROAD,
		"Visits are the passenger stops with an interchange, in plan order")
	if route == null:
		return false
	check(route.visit_of_point(0) == 0 and route.visit_of_point(2) == 1 and route.visit_of_point(1) == -1 and route.visit_of_point(4) == -1,
		"Plan points map to their visits; other points are none")
	var back: float = 20.0 + Vector3(0, 0, -120).distance_to(Vector3(30, 0, -100)) + Vector3(30, 0, -100).distance_to(Vector3.ZERO)
	check(near(route.ride_metres(0, 1), 100.0) and near(route.ride_metres(1, 0), back),
		"Sections measure straight lines through every point, back to the start on a repeating plan")
	plan.points = [stop_point(10, true), stop_point(13, false)]
	check(RouteTransitBuilder.build(plan, stops, depot_at) == null, "A plan with one passenger stop gives no route")
	return true

## Stops hold their interchange weakly (the interchange catalog owns it); the test keeps them alive.
var _interchanges: Array[InterchangeData] = []

func station(num: int, interchange_num: int, position: Vector3) -> RoadStationData:
	var stop := RoadStationData.new(num, "Stop %d" % num)
	stop.position = position
	if interchange_num >= 0:
		var interchange := InterchangeData.new()
		interchange.num = interchange_num
		_interchanges.append(interchange)
		stop.interchange = interchange
	return stop

func stop_point(num: int, serve: bool) -> RoutePoint:
	var point := RoutePoint.new()
	point.kind = RoutePoint.Kind.STOP
	point.target_num = num
	point.serve_passengers = serve
	return point

func depot_point() -> RoutePoint:
	var point := RoutePoint.new()
	point.kind = RoutePoint.Kind.DEPOT
	return point

## Registration: routes count while their owner drives them, and drop out when it stops or is freed.
func test_manager() -> bool:
	var manager := PassengerTransitManager.new()
	tree.root.add_child(manager)
	var changes: Array[int] = [0]
	manager.network_changed.connect(func(): changes[0] += 1)
	var first_bus := Node.new()
	var second_bus := Node.new()
	tree.root.add_child(first_bus)
	tree.root.add_child(second_bus)
	var main_line := bus([1, 2, 3], [100.0, 200.0])
	manager.register_route(first_bus, main_line)
	check(manager.route_of(first_bus) == main_line and manager.is_reachable(1, 3) and changes[0] == 1,
		"A registered route counts at once")
	var feeder := bus([3, 4], [100.0])
	manager.register_route(second_bus, feeder)
	# The manager gives each bus its own lap as headway, so on top of 250 + 300 + 250 + 100 come the
	# waits for both: main line 300 m + 3 stops ≈ 88 s a lap, feeder 100 m + 2 stops ≈ 44 s.
	var waits: float = TransitCostModel.wait_cost(TransitHeadway.estimate_lap(main_line)) + TransitCostModel.wait_cost(TransitHeadway.estimate_lap(feeder))
	check(manager.is_reachable(1, 4) and near(manager.best_cost(1, 4), 900.0 + waits), "Routes connect through shared interchanges")
	var hops: Array[Dictionary] = manager.next_hops(1, 3)
	check(hops.size() == 1 and hops[0].route == main_line and hops[0].visit == 0 and hops[0].alight == 2,
		"next_hops tells which route passengers take and where they get off")
	manager.register_route(first_bus, bus([1], []))
	check(manager.route_of(first_bus) == null and not manager.is_reachable(1, 3), "Registering an unusable route unregisters the owner")
	manager.register_route(first_bus, main_line)
	second_bus.free()
	check(not manager.is_reachable(1, 4) and manager.running_routes().size() == 1, "A freed vehicle's route drops out by itself")
	manager.unregister_route(first_bus)
	check(manager.running_routes().is_empty() and not manager.is_reachable(1, 3), "A stopped route no longer counts")
	first_bus.free()
	manager.free()
	return true


## How often a vehicle comes. Estimate = lap metres / lap speed + 15 s per visit; bus lap speed 7 m/s.
func test_headway() -> bool:
	# A 700 m loop with two visits: 700 / 7 = 100 s driving + 2 × 15 s at the stops = 130 s a lap.
	var loop := line(EnumInfrDomain.ROAD, true, [1, 2], [300.0, 400.0])
	check(near(TransitHeadway.estimate_lap(loop), 130.0), "The lap estimate is driving time plus stop time")
	check(near(TransitHeadway.of(loop, 1), 130.0) and near(TransitHeadway.of(loop, 2), 65.0),
		"One vehicle comes once a lap; two share it (130 s, then every 65 s)")
	check(near(TransitHeadway.of(loop, 2, 200.0), 100.0), "A measured lap replaces the estimate (200 s / 2)")
	check(TransitHeadway.of(loop, 0) == INF and TransitHeadway.of(loop, 0, 200.0) == INF,
		"Without vehicles nothing comes: no headway, whatever was measured")
	# Trams estimate at 6 m/s: 600 / 6 = 100 s + 30 s.
	var tram := line(EnumInfrDomain.TRAM, true, [1, 2], [300.0, 300.0])
	check(near(TransitHeadway.estimate_lap(tram), 130.0), "Each mode estimates at its own lap speed")
	var nowhere := line(EnumInfrDomain.ROAD, false, [1, 2], [0.0])
	check(TransitHeadway.estimate_lap(nowhere) == INF and TransitHeadway.of(nowhere, 3) == INF,
		"A route without length has nothing to estimate from")
	# For the player (Line Manager): seconds under 90, then minutes; ≈ while only estimated.
	check(TransitHeadway.label(45.0, true) == "every 45 s" and TransitHeadway.label(29.3, false) == "every ≈ 29 s",
		"Short headways in seconds, ≈ while estimated: %s" % TransitHeadway.label(29.3, false))
	check(TransitHeadway.label(180.0, true) == "every 3 min" and TransitHeadway.label(INF, true) == "no vehicles"
		and TransitHeadway.label(0.0, true) == "—", "Longer ones in minutes; empty lines say so")
	return true

## A stand-in for a bus: all the network asks a vehicle is its line number.
class FakeVehicle extends Node:
	var line_num: int = 0

## Lines in the network (6a): one route per line from its own plan, counted even without vehicles;
## vehicles on it share that route and set its headway (6b); vehicles on no line keep their own.
func test_line_routes() -> bool:
	var manager := PassengerTransitManager.new()
	tree.root.add_child(manager)
	var store := LineStore.new()
	manager.lines = store
	# Stop 10 at interchange 100 and stop 12 at 120, 100 m apart; stop 13 at 130.
	manager.stops = {
		10: station(10, 100, Vector3.ZERO),
		12: station(12, 120, Vector3(0, 0, -100)),
		13: station(13, 130, Vector3(30, 0, -100)),
	}
	var changes: Array[int] = [0]
	manager.network_changed.connect(func(): changes[0] += 1)
	check(manager.network().routes.is_empty(), "No lines, no vehicles: nothing to plan with")

	# A circular line 100 -> 120 -> back: 200 m a lap, estimate 200 / 7 + 2 × 15 = 58.57 s.
	var plan := RoutePlan.new()
	plan.points = [stop_point(10, true), stop_point(12, true)]
	plan.repeat_route = true
	var ring: TransitLine = store.create(EnumInfrDomain.ROAD, plan, "Ring")
	check(changes[0] == 1, "Adding a line changes the network")
	var empty: TransitRoute = manager.line_route(ring.num)
	check(empty != null and empty.line_num == ring.num and str(empty.stops) == "[100, 120]" and empty.circular,
		"A line is a route of its own, built from its plan")
	if empty == null:
		return false
	check(empty.vehicles == 0 and empty.headway == INF and manager.is_reachable(100, 120),
		"An empty line still counts: passengers can plan with it, nothing comes yet (no headway)")

	# Two buses on the line: still one route, now with two vehicles sharing the lap.
	var first := FakeVehicle.new()
	var second := FakeVehicle.new()
	for car: FakeVehicle in [first, second]:
		tree.root.add_child(car)
		car.line_num = ring.num
		manager.register_route(car, line(EnumInfrDomain.ROAD, true, [100, 120], [100.0, 100.0]))
	var shared: TransitRoute = manager.line_route(ring.num)
	check(manager.network().routes.size() == 1 and shared.vehicles == 2, "Two buses on a line are one route with two vehicles")
	check(near(shared.headway, (200.0 / 7.0 + 30.0) / 2.0), "Until a lap is measured, the estimate is shared by both buses")
	check(manager.route_of(first) != null and manager.route_of(first) != shared,
		"Each bus keeps its own registered route for serving its stops")
	ring.lap_seconds = 120.0
	manager.invalidate()
	check(near(manager.line_route(ring.num).headway, 60.0), "A measured lap sets the headway: 120 s / 2 buses")

	# A bus on no line counts with its own route, as before lines.
	var shuttle := FakeVehicle.new()
	tree.root.add_child(shuttle)
	manager.register_route(shuttle, bus([120, 130], [30.0]))
	check(manager.network().routes.size() == 2 and manager.is_reachable(100, 130), "A bus on no line adds its own route")
	var own: TransitRoute = manager.route_of(shuttle)
	check(own.line_num == 0 and own.vehicles == 1 and near(own.headway, 30.0 / 7.0 + 30.0),
		"Its headway is its own lap: 30 / 7 + 2 × 15 s")

	# Taken off the line, a bus counts on its own route; the line keeps one vehicle.
	first.line_num = 0
	manager.invalidate()
	check(manager.network().routes.size() == 3 and manager.line_route(ring.num).vehicles == 1,
		"A released bus drives its own route again, and the line has one vehicle less")

	# A removed line drops out; its remaining bus counts on its own route.
	var before: int = changes[0]
	store.remove(ring.num)
	check(changes[0] > before and manager.line_route(ring.num) == null, "Removing a line changes the network and drops its route")
	check(manager.network().routes.size() == 3 and manager.is_reachable(100, 120),
		"The removed line's bus still counts, now with its own route")

	# A line without a usable route (a new line has an empty plan) gives nothing to plan with.
	var draft: TransitLine = store.create(EnumInfrDomain.ROAD)
	check(manager.line_route(draft.num) == null and manager.network().routes.size() == 3, "A line without a route adds nothing")

	# A new store (a new session) is noticed by itself.
	manager.lines = LineStore.new()
	check(manager.line_route(draft.num) == null and manager.network().routes.size() == 3, "A new line store replaces the old lines")
	store.create(EnumInfrDomain.ROAD, plan)
	check(manager.network().routes.size() == 3, "and the old store is no longer heard")

	for car: Node in [first, second, shuttle]:
		car.free()
	manager.free()
	return true

## A route with a headway set by hand, as the manager would set it.
func timed(stops: Array[int], sections: Array[float], headway: float, mode: StringName = EnumInfrDomain.ROAD) -> TransitRoute:
	var route := line(mode, false, stops, sections)
	route.headway = headway
	return route

## Waiting (6c): planning adds half the headway at 10 per second; a vehicle already at the stop
## costs no wait; an empty line is waited for as if it ran hourly.
func test_waiting() -> bool:
	check(near(TransitCostModel.wait_cost(60.0), 300.0) and near(TransitCostModel.wait_cost(1200.0), 6000.0),
		"Every minute costs 300 of waiting, every 20 minutes 6000")
	check(near(TransitCostModel.wait_cost(INF), 18000.0) and TransitCostModel.wait_cost(0.0) == 0.0,
		"An empty line waits half an hour (18000); an unknown headway costs nothing")

	# Same 1000 m, one bus every minute, one every 20: 250 + 300 + 1000 = 1550 against 7250.
	var frequent := timed([1, 3], [1000.0], 60.0)
	var rare := timed([1, 3], [1000.0], 1200.0)
	var pair := TransitNetwork.of([rare, frequent])
	check(near(pair.best_cost(1, 3), 1550.0), "The frequent bus is the way to plan with")
	check(PassengerBoardingPolicy.boards(pair, rare, 0, 3),
		"but the rare bus, already standing there, is taken (1250 with no wait, within 15 % of 1550)")
	# A frequent bus with a long detour loses: 250 + 300 + 8000 = 8550 against the rare 7250.
	var detour := timed([1, 3], [8000.0], 60.0)
	check(near(TransitNetwork.of([rare, detour]).best_cost(1, 3), 7250.0), "A big enough detour still loses to the rare bus")

	# Running beats empty, whatever the mode: an empty rail line of 1000 m (250 + 18000 + 800 = 19050)
	# against a bus every 10 minutes on 5000 m (250 + 3000 + 5000 = 8250).
	var empty_rail := timed([1, 3], [1000.0], INF, EnumInfrDomain.RAIL)
	var slow_bus := timed([1, 3], [5000.0], 600.0)
	check(near(TransitNetwork.of([empty_rail, slow_bus]).best_cost(1, 3), 8250.0), "A running bus beats an empty rail line")
	# Where only an empty line connects, passengers still plan with it: 1 -> 3 by bus, 3 -> 4 empty.
	var gap := TransitNetwork.of([slow_bus, timed([3, 4], [500.0], INF)])
	check(near(gap.best_cost(1, 4), 8250.0 + 250.0 + 18000.0 + 500.0) and gap.is_reachable(1, 4),
		"An empty line that fills a gap is still a way to the target")
	check(PassengerBoardingPolicy.boards(gap, slow_bus, 0, 4), "and passengers set off towards it")
	return true

## Headway updates (6d): laps are measured quietly, so the network looks for itself whether a line's
## headway moved more than 20 % and rebuilds; small creeping changes keep the network as it is.
func test_headway_drift() -> bool:
	check(not TransitHeadway.drifted(100.0, 110.0, 0.2) and TransitHeadway.drifted(100.0, 130.0, 0.2)
		and TransitHeadway.drifted(100.0, 70.0, 0.2), "Drift is more than 20 % either way")
	check(not TransitHeadway.drifted(INF, INF, 0.2) and TransitHeadway.drifted(INF, 50.0, 0.2) and TransitHeadway.drifted(50.0, INF, 0.2),
		"Getting a first vehicle or losing the last always counts; still empty does not")

	var manager := PassengerTransitManager.new()
	tree.root.add_child(manager)
	manager.lines = LineStore.new()
	manager.stops = {10: station(10, 100, Vector3.ZERO), 12: station(12, 120, Vector3(0, 0, -100))}
	var plan := RoutePlan.new()
	plan.points = [stop_point(10, true), stop_point(12, true)]
	plan.repeat_route = true
	var ring: TransitLine = manager.lines.create(EnumInfrDomain.ROAD, plan)
	var cars: Array[FakeVehicle] = [FakeVehicle.new(), FakeVehicle.new()]
	for car: FakeVehicle in cars:
		tree.root.add_child(car)
		car.line_num = ring.num
		manager.register_route(car, line(EnumInfrDomain.ROAD, true, [100, 120], [100.0, 100.0]))
	# Estimated lap 200 / 7 + 30 = 58.57 s, two buses: every 29.3 s.
	var built: TransitNetwork = manager.network()
	# The Line Manager reads the same headway (6h) from Managers.passenger_transit.
	var old_transit: PassengerTransitManager = Managers.passenger_transit
	Managers.passenger_transit = manager
	check(LineList.frequency_of(ring) == "every ≈ 29 s", "The Line Manager shows the estimate: %s" % LineList.frequency_of(ring))
	ring.lap_seconds = 62.0
	check(manager.network() == built, "A measured lap close to the estimate (31 s, +6 %) keeps the network")
	ring.lap_seconds = 120.0
	var rebuilt: TransitNetwork = manager.network()
	check(rebuilt != built and near(manager.line_route(ring.num).headway, 60.0),
		"A clearly longer lap (60 s, about twice) rebuilds it with the new headway")
	check(LineList.frequency_of(ring) == "every 60 s", "and the Line Manager shows the measured one: %s" % LineList.frequency_of(ring))
	Managers.passenger_transit = old_transit
	ring.lap_seconds = 130.0
	check(manager.network() == rebuilt, "The next small step (65 s, +8 %) changes nothing again")
	for car: FakeVehicle in cars:
		car.free()
	manager.free()
	return true

## Giving up (lines 7a): each waiting passenger leaves with chance 1 − e^(−t / patience), here 240 s; whole numbers
## drawn one by one; those whose only way is an empty line are protected.
func test_patience() -> bool:
	check(PassengerPatience.PATIENCE_SECONDS == GameConstants.PASSENGER_PATIENCE_SECONDS, "Patience comes from GameConstants")
	check(near(PassengerPatience.leave_chance(240.0, 240.0), 1.0 - exp(-1.0)) and PassengerPatience.leave_chance(0.0) == 0.0
		and PassengerPatience.leave_chance(10.0, 0.0) == 0.0, "After one patience 63 % have left; no time or no limit, nobody")
	# Splitting the time changes nothing: staying through two halves = staying through the whole.
	var half: float = 1.0 - PassengerPatience.leave_chance(60.0, 240.0)
	check(near((half * half) * 1000.0, (1.0 - PassengerPatience.leave_chance(120.0, 240.0)) * 1000.0), "Two short ticks equal one long one")

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# 1000 waiting, 24 s: expected 1000 × (1 − e^(−0.1)) ≈ 95, standard deviation ≈ 9.
	var left: int = PassengerPatience.leaving(1000, 24.0, rng, 240.0)
	check(left > 60 and left < 130, "About a tenth give up in a tenth of the patience: %d" % left)
	check(PassengerPatience.leaving(0, 24.0, rng) == 0 and PassengerPatience.leaving(5, 0.0, rng) == 0, "Nobody waiting or no time: nobody leaves")
	check(PassengerPatience.leaving(5, 1.0e6, rng, 240.0) == 5, "Wait long enough and everybody goes")

	# 1 -> 3 by a running bus, 3 -> 4 only by an empty line.
	var bus_route := timed([1, 3], [500.0], 60.0)
	var empty_line := timed([3, 4], [500.0], INF)
	var full := TransitNetwork.of([bus_route, empty_line])
	var running := TransitNetwork.of([bus_route])
	check(PassengerPatience.protected(full, running, 1, 4) and PassengerPatience.protected(full, running, 3, 4),
		"Passengers whose way needs the empty line keep waiting")
	check(not PassengerPatience.protected(full, running, 1, 3), "Those a running line serves have normal patience")
	check(not PassengerPatience.protected(full, running, 1, 9), "and so do those nothing reaches at all")
	return true
