## Passengers on automatic routes, without a running world: one route (TransitRoute), the network
## of all routes and its best costs (TransitNetwork), get-on / get-off rules (PassengerBoardingPolicy),
## the bus plan adapter (RoadTransitRouteBuilder) and route registration (PassengerTransitManager).
## Serving real stops with real vehicles is tested in road_route_transfer_suite.gd.
##
## Costs below follow TransitCostModel: bus 1.0, tram 0.9, rail 0.8 per metre, 250 per boarding,
## 15 % slack. If those numbers are retuned, the expected values here change with them.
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
	for test: Callable in [test_route, test_network, test_mode_priority, test_policy, test_policy_changes, test_builder, test_manager]:
		if test.call() != true:
			check(false, "%s aborted" % test.get_method())
	print("Passenger transit tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

## A route through `stops` (interchange numbers), `legs[i]` metres from visit i to i + 1. A circular
## route takes one more leg, from the last visit back to the first.
func line(mode: StringName, circular: bool, stops: Array[int], legs: Array[float]) -> TransitRoute:
	var route := TransitRoute.of(mode, circular)
	for index: int in stops.size():
		route.add_visit(stops[index], 0.0 if index == 0 else legs[index - 1])
	route.close(legs[stops.size() - 1] if circular and legs.size() >= stops.size() else 0.0)
	return route

func bus(stops: Array[int], legs: Array[float]) -> TransitRoute:
	return line(EnumInfrDomain.ROAD, false, stops, legs)

## Costs are sums of floats; compare with a small margin. (Arrays are compared as text with str(),
## which ignores whether an array is typed.)
func near(a: float, b: float) -> bool:
	return absf(a - b) < 0.01

func test_route() -> bool:
	var open := bus([1, 2, 3], [100.0, 200.0])
	check(str(open.ahead(0)) == "[1, 2]" and open.ahead(2).is_empty(), "A route that does not repeat ends at its last visit")
	check(near(open.ride_metres(0, 2), 300.0) and open.ride_metres(2, 0) == INF and open.ride_metres(1, 1) == INF,
		"Riding adds up the legs, and only forwards")
	var loop := line(EnumInfrDomain.ROAD, true, [1, 2, 3], [100.0, 200.0, 300.0])
	check(str(loop.ahead(2)) == "[0, 1]", "A circular route looks ahead one full loop, nearest first")
	check(near(loop.ride_metres(2, 1), 400.0) and near(loop.ride_metres(1, 0), 500.0), "A circular route wraps round through its closing leg")
	var rail := line(EnumInfrDomain.RAIL, false, [1, 2], [100.0])
	check(near(rail.ride_cost(0, 1), 80.0) and near(open.ride_cost(0, 1), 100.0), "Riding cost is metres times the mode factor")
	check(not bus([1], []).is_usable(), "A route with one visit carries nobody anywhere")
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
	var plan := RoadRoutePlan.new()
	plan.points = [stop_point(10, true), stop_point(11, true), stop_point(12, true), depot_point(), stop_point(13, false)]
	plan.repeat_route = true
	var depot_at := func(point: RoadRoutePoint) -> Vector3:
		return Vector3(0, 0, -120) if point.kind == RoadRoutePoint.Kind.DEPOT else Vector3.INF
	var route: TransitRoute = RoadTransitRouteBuilder.build(plan, stops, depot_at)
	check(route != null and str(route.stops) == "[100, 120]" and route.circular and route.mode == EnumInfrDomain.ROAD,
		"Visits are the passenger stops with an interchange, in plan order")
	if route == null:
		return false
	check(route.visit_of_point(0) == 0 and route.visit_of_point(2) == 1 and route.visit_of_point(1) == -1 and route.visit_of_point(4) == -1,
		"Plan points map to their visits; other points are none")
	var back: float = 20.0 + Vector3(0, 0, -120).distance_to(Vector3(30, 0, -100)) + Vector3(30, 0, -100).distance_to(Vector3.ZERO)
	check(near(route.ride_metres(0, 1), 100.0) and near(route.ride_metres(1, 0), back),
		"Legs measure straight lines through every point, back to the start on a repeating plan")
	plan.points = [stop_point(10, true), stop_point(13, false)]
	check(RoadTransitRouteBuilder.build(plan, stops, depot_at) == null, "A plan with one passenger stop gives no route")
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

func stop_point(num: int, serve: bool) -> RoadRoutePoint:
	var point := RoadRoutePoint.new()
	point.kind = RoadRoutePoint.Kind.STOP
	point.target_num = num
	point.serve_passengers = serve
	return point

func depot_point() -> RoadRoutePoint:
	var point := RoadRoutePoint.new()
	point.kind = RoadRoutePoint.Kind.DEPOT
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
	manager.register_route(second_bus, bus([3, 4], [100.0]))
	check(manager.is_reachable(1, 4) and near(manager.best_cost(1, 4), 900.0), "Routes connect through shared interchanges")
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
