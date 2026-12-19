extends RefCounted

var tree: SceneTree
var host: Node3D
var stops: Dictionary = {}
var road: RoadData
## Industries made by tests; they register in GlobalState, so the suite removes them again.
var industries: Array[IndustryData] = []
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
	GameTypes.ensure_initialized()
	var old_stops: RoadStopsLoader = Managers.road_stops
	var old_roads: RoadsLoader = Managers.roads
	var old_vehicles: VehiclePlacer = Managers.vehicles
	var old_catalog: InterchangesLoader = Managers.interchanges
	var old_transit: PassengerTransitManager = Managers.passenger_transit
	var old_industries: IndustrySpawner = Managers.industries
	var old_lines: LineStore = Managers.lines
	_setup()
	# Tests may switch the global driving mode; each one starts from the game default.
	var default_follow: bool = RoadVehicle3D.follow_road_path
	for test: StringName in test_names():
		RoadVehicle3D.follow_road_path = default_follow
		if await call(test) != true:
			check(false, "%s aborted" % test)
	RoadVehicle3D.follow_road_path = default_follow
	host.free()
	Managers.road_stops = old_stops
	Managers.roads = old_roads
	Managers.vehicles = old_vehicles
	Managers.interchanges = old_catalog
	Managers.passenger_transit = old_transit
	Managers.industries = old_industries
	Managers.lines = old_lines
	for industry: IndustryData in industries:
		GlobalState.industries.erase(industry)
	print("%s: %d passed, %d failures" % [suite_name(), passed, failures])
	return 0 if failures == 0 else 1

func test_names() -> Array[StringName]:
	return [&"test_cargo", &"test_passengers", &"test_invalid_actions", &"test_ordered_execution", &"test_coincident_repeat", &"test_physical_passenger_route", &"test_auto_passengers", &"test_physical_auto_passengers", &"test_physical_auto_freight", &"test_hand_service", &"test_hand_leave_line", &"test_send_home", &"test_town_satisfaction"]

func suite_name() -> String:
	return "Road route transfer tests"

func _setup() -> void:
	host = Node3D.new()
	tree.root.add_child(host)
	Managers.road_stops = RoadStopsLoader.new()
	Managers.roads = RoadsLoader.new()
	Managers.vehicles = VehiclePlacer.new()
	Managers.interchanges = InterchangesLoader.new()
	Managers.passenger_transit = PassengerTransitManager.new()
	# IndustryData registers itself here (test_physical_auto_freight).
	Managers.industries = IndustrySpawner.new()
	for service: Node in [Managers.road_stops, Managers.roads, Managers.vehicles, Managers.interchanges, Managers.passenger_transit, Managers.industries]:
		host.add_child(service)
	road = RoadMapper.road_from_data_json({"num": 100, "type": "rural_road", "autosmooth": false, "points": [
		{"pos": [0, 0, 0]}, {"pos": [0, 0, -30]}, {"pos": [0, 0, -60]}, {"pos": [0, 0, -100]}]})
	road.build_curve()
	Managers.roads.storage._list.append(road)
	Managers.roads.storage._by_id[100] = road
	var view: RoadWay3D = RoadWay3D.of(road)
	Managers.roads.add_child(view)
	Managers.roads.storage.add_container(view)

func _stop(id: int, index: int = 0, interchange_id: int = -1) -> RoadStationData:
	var data := RoadStationData.new(id, "Stop %d" % id)
	if interchange_id >= 0:
		var catalog: InterchangesLoader = Managers.interchanges
		var interchange: InterchangeData = catalog.by_num.get(interchange_id)
		if interchange == null:
			interchange = InterchangeData.new()
			interchange.num = interchange_id
			interchange.interchange_name = "Station %d" % interchange_id
			catalog.by_num[interchange_id] = interchange
			catalog.interchanges.append(interchange)
		data.interchange = interchange
		interchange.stops.append(data)
	data.road_num = road.num
	data.anchor = LineAnchor.new(index)
	data.position = road.nodes[index].position + Vector3(4, 0, 0)
	data.hide_building = true
	var view: BusStop3D = load("res://scenes/subscenes/infr/station/bus_stop_3d.tscn").instantiate()
	view.station = data
	Managers.road_stops.add_child(view)
	Managers.road_stops.containers_by_num[id] = view
	Managers.interchanges.stops_by_num[id] = data
	stops[id] = data
	return data

func _vehicle(key: String = "ifa_w50_covered") -> RoadVehicle3D:
	var body := RoadVehicle3D.of(key)
	body.freeze = true
	body.set_physics_process(false)
	host.add_child(body)
	return body

func _point(id: int, actions: Array[RouteAction] = []) -> RoutePoint:
	var point := RoutePoint.new()
	point.kind = RoutePoint.Kind.STOP
	point.target_num = id
	point.actions = actions
	return point

func _action(kind: RouteAction.Kind, goods: Array[StringName], goals: Array[int] = []) -> RouteAction:
	var action := RouteAction.new()
	action.kind = kind
	action.goods = goods
	action.passenger_interchange_targets = goals
	return action

func _execute(body: RoadVehicle3D, stop: AbstractStation, action: RouteAction) -> RouteTransferResult:
	return RouteTransferService.execute(body, _point(stop.num), action, stops)

# Ordered, stable cargo rows share the truck's capacity and conserve each resource.
func test_cargo() -> bool:
	var stop: RoadStationData = _stop(0)
	var body: RoadVehicle3D = _vehicle()
	var stock: GoodsInventory = stop.get_inventory_view().get_inventory()
	var capacity: float = body.get_inventory().amount_max
	stock.change_stack(&"lumber", -1, capacity + 1)
	stock.change_stack(&"tools", -1, 3)
	var load := _action(RouteAction.Kind.LOAD, [&"lumber", &"tools"])
	var result: RouteTransferResult = _execute(body, stop, load)
	check(result.error.is_empty() and result.moved == capacity, "Load moves up to the IFA's shared capacity")
	check(body.get_inventory().get_amount("lumber") == capacity and stock.get_amount("lumber") == 1, "Cargo load conserves lumber")
	check(stock.get_amount("tools") == 3, "Later selected resources cannot overfill the vehicle")
	result = _execute(body, stop, load)
	check(result.error.is_empty() and result.moved == 0, "Loading a full vehicle is a successful no-op")

	var component: InventoryContainer = InventoryContainer.find_on(stop.get_inventory_view())
	component.capacity_override = 6
	var unload := _action(RouteAction.Kind.UNLOAD, [&"lumber"])
	result = _execute(body, stop, unload)
	check(result.error.is_empty() and result.moved == 2, "Unloading respects remaining stop capacity")
	check(body.get_inventory().get_amount("lumber") == capacity - 2 and stock.get_amount("lumber") == 3, "Partial unload leaves excess aboard")
	result = _execute(body, stop, unload)
	check(result.error.is_empty() and result.moved == 0, "Unloading at a full stop does not wait indefinitely")
	body.free()
	return true

# Passenger selection stays goal-specific. At their goal they leave the simulation,
# even if its waiting inventory is full; other batches remain aboard or waiting.
func test_passengers() -> bool:
	var previous_player: PlayerAvatar = GlobalState.player
	var player := PlayerAvatar.new()
	GlobalState.player = player
	var origin: RoadStationData = _stop(10)
	# Both stops serve interchange 11. Unload at the second physical stop.
	_stop(11, 0, 11)
	var destination: RoadStationData = _stop(111, 0, 11)
	_stop(12, 0, 12)
	var body: RoadVehicle3D = _vehicle("trabant_601_green")
	var stock: GoodsInventory = origin.get_inventory_view().get_inventory()
	stock.change_stack(&"passenger", 11, 3)
	stock.change_stack(&"passenger", 12, 2)
	stock.change_stack(&"passenger", -1, 1)
	var result: RouteTransferResult = _execute(body, origin, _action(RouteAction.Kind.LOAD, [&"passenger"], [11]))
	check(result.error.is_empty() and result.moved == 3, "Load selects only the requested interchange")
	check(stock.stack_amount(&"passenger", 12) == 2 and stock.stack_amount(&"passenger") == 1, "Other and unassigned passenger batches are untouched")
	result = _execute(body, origin, _action(RouteAction.Kind.LOAD, [&"passenger"], [12]))
	check(result.error.is_empty() and result.moved == 1, "Passenger loading respects whole-person capacity")
	check(player.company.cash == CompanyData.STARTING_CASH, "Boarding passengers earns no income")

	var target_stock: GoodsInventory = destination.interchange.inventory
	target_stock.amount_max = 0
	var unload := _action(RouteAction.Kind.UNLOAD, [&"passenger"], [11])
	result = _execute(body, destination, unload)
	check(result.error.is_empty() and result.completed_passengers == 3, "Arriving passengers complete their trips despite a full waiting room")
	check(body.get_inventory().storage.total_passengers == 1 and target_stock.storage.total_passengers == 0, "Finished passengers are removed rather than added to waiting stock")
	result = _execute(body, destination, unload)
	check(result.error.is_empty() and result.moved == 0, "Repeated arrival cannot remove a different destination batch")

	var stop_end: InventoryEndpoint = InventoryEndpoint.from_node(destination.get_inventory_view())
	var wrong_goal := InventoryStack.new(&"passenger", 1, 12)
	check(not InventoryTransferService.completes_passenger_trip(stop_end, wrong_goal), "The wrong interchange cannot complete the trip")
	target_stock.amount_max = 10
	result = _execute(body, destination, _action(RouteAction.Kind.UNLOAD, [&"passenger"], [12]))
	check(result.error.is_empty() and result.completed_passengers == 0 and result.moved == 1, "Explicit intermediate unload preserves a waiting passenger's onward goal")
	check(target_stock.stack_amount(&"passenger", 12) == 1, "Intermediate passengers retain the original destination ID")
	# Stop 10 belongs to no interchange, so the trip has no known origin and pays the base fare
	# (distance fares since 2026-12-06; before, a flat 100 per passenger).
	check(player.company.passengers_delivered == 3 and player.company.cash == CompanyData.STARTING_CASH + 3 * PassengerFares.BASE_FARE,
		"Only arrivals at the correct interchange are counted and paid once")
	GlobalState.player = previous_player
	player.free()
	body.free()
	return true

# Runtime validation covers changed access and action data before changing stock.
func test_invalid_actions() -> bool:
	var stop: RoadStationData = _stop(15)
	var body: RoadVehicle3D = _vehicle()
	var stock: GoodsInventory = stop.get_inventory_view().get_inventory()
	stock.change_stack(&"lumber", -1, 4)
	var load := _action(RouteAction.Kind.LOAD, [&"lumber"])
	body.player_driving = true
	check(not _execute(body, stop, load).error.is_empty(), "Manual control prevents automatic transfers")
	body.player_driving = false
	body.linear_velocity = Vector3(0, 0, 2)
	check(not _execute(body, stop, load).error.is_empty(), "A moving vehicle cannot transfer")
	body.linear_velocity = Vector3.ZERO
	body.position.x = 30
	check(not _execute(body, stop, load).error.is_empty(), "A distant stop cannot transfer")
	body.position = Vector3.ZERO
	check(not _execute(body, stop, _action(RouteAction.Kind.LOAD, [&"passenger"], [11])).error.is_empty(), "Vehicle cargo category is validated")
	check(not _execute(body, stop, _action(RouteAction.Kind.LOAD, [&"missing"])).error.is_empty(), "Unknown goods are rejected")
	check(not RouteTransferService.execute(body, _point(999), load, stops).error.is_empty(), "Deleted stops are rejected")
	check(stock.get_amount("lumber") == 4 and body.get_inventory().amount_used == 0, "Rejected actions leave both inventories unchanged")
	body.free()
	return true

# Starting beside a stop while driving must not mutate stock. Then verify unload
# before load, next-point advancement, and no repeat once the visit is complete.
func test_ordered_execution() -> bool:
	var first: RoadStationData = _stop(20)
	var last: RoadStationData = _stop(21, 3)
	var body: RoadVehicle3D = _vehicle()
	body.position.y = 0.8
	# This fixture tests actions only; face the next stop to avoid a U-turn phase.
	body.rotation.y = PI
	var capacity: float = body.get_inventory().amount_max
	body.get_inventory().change_stack(&"lumber", -1, capacity)
	var stock: GoodsInventory = first.get_inventory_view().get_inventory()
	stock.change_stack(&"tools", -1, capacity)
	var unload := _action(RouteAction.Kind.UNLOAD, [&"lumber"])
	var load := _action(RouteAction.Kind.LOAD, [&"tools"])
	body.route_plan.points = [_point(20, [unload, load]), _point(21, [load])]
	body.player_driving = true
	check(body.plan_execution.start(body), "Plan starts beside the first stop under manual control")
	body.plan_execution.tick(body)
	check(body.get_inventory().get_amount("lumber") == capacity and stock.get_amount("tools") == capacity, "Start and manual tick do not execute stop actions")
	body.player_driving = false
	body.linear_velocity = Vector3(0, 0, 2)
	body.plan_execution.tick(body)
	check(body.get_inventory().get_amount("tools") == 0, "Servicing waits until the vehicle is stationary")
	body.linear_velocity = Vector3.ZERO
	body.plan_execution.tick(body)
	check(body.get_inventory().get_amount("lumber") == 0 and body.get_inventory().get_amount("tools") == capacity, "Ordered unload frees capacity for the following load")
	check(body.plan_execution.running and body.plan_execution.current_point == 1, "Successful actions advance to the next visit")

	body.global_position = road.nodes[3].position + Vector3.UP * 0.8
	body.mark_arrived()
	body.plan_execution.tick(body)
	body.plan_execution.tick(body)
	check(body.plan_execution.status == "Plan complete", "No stock at the final load action still completes the plan")
	var amount: float = body.get_inventory().amount_used
	body.plan_execution.tick(body)
	check(body.get_inventory().amount_used == amount, "Completed plans do not repeat their actions")
	body.free()
	return true

# Coincident points are valid, but repeating them must yield control each tick.
func test_coincident_repeat() -> bool:
	_stop(22)
	var body: RoadVehicle3D = _vehicle()
	body.set_physics_process(false)
	body.position.y = 0.8
	# Match this side's permitted approach so both visits are already satisfied.
	body.rotation.y = PI
	body.route_plan.points = [_point(22), _point(22)]
	body.route_plan.repeat_route = true
	check(body.plan_execution.start(body), "Repeating coincident visits start without blocking: " + body.plan_execution.status)

	# Several synchronous ticks should return promptly and remain stoppable.
	for tick: int in range(3):
		body.plan_execution.tick(body)
	check(body.plan_execution.running, "Coincident repeating visits remain active across ticks")
	body.plan_execution.stop(body)
	check(not body.plan_execution.running, "Repeating coincident visits can be stopped")
	body.free()
	return true

# Real physics picks up passengers at one roadside stop and finishes their trips
# at another, using the same controller and arrival path as the game.
func test_physical_passenger_route() -> bool:
	var origin: RoadStationData = _stop(30, 1)
	var destination: RoadStationData = _stop(31, 3, 31)
	var stock: GoodsInventory = origin.get_inventory_view().get_inventory()
	stock.change_stack(&"passenger", 31, 4)
	var depot := RoadDepotData.new()
	depot.road_num = road.num
	depot.road_pos = "START"
	var body: RoadVehicle3D = Managers.vehicles.spawn_road_vehicle_at_depot("trabant_601_green", depot)
	check(body != null, "Passenger car spawns for physical integration")
	if body == null:
		return false
	var load := _action(RouteAction.Kind.LOAD, [&"passenger"], [31])
	var unload := _action(RouteAction.Kind.UNLOAD, [&"passenger"], [31])
	body.route_plan.points = [_point(30, [load]), _point(31, [unload])]
	var changes: Array[int] = [0]
	body.get_inventory().goods_change.connect(func(): changes[0] += 1)
	check(body.plan_execution.start(body), "Physical passenger route starts")
	for frame: int in range(2700):
		await tree.physics_frame
	check(body.plan_execution.status == "Plan complete", "Vehicle reaches both physical stops and completes both actions")
	check(changes[0] == 2 and body.get_inventory().storage.total_passengers == 0, "Exactly one pickup and one completed-trip mutation occur")
	check(stock.storage.total_passengers == 0 and destination.get_inventory_view().get_inventory().storage.total_passengers == 0, "Finished trips leave no passengers waiting at either stop")
	check(body.global_position.z < -95, "Transfers finish at the actual destination rather than before arrival")
	body.free()
	return true

# Automatic passenger service (PassengerTransitManager.serve_stop): a bus route through interchanges
# 41 -> 42 -> 43 and a feeder from 42 to 44. Passengers board for any stop the routes reach, get off
# at their target or to change, and those for unreachable places keep waiting.
func test_auto_passengers() -> bool:
	var first: RoadStationData = _stop(41, 0, 41)
	var middle: RoadStationData = _stop(42, 1, 42)
	var last: RoadStationData = _stop(43, 2, 43)
	_stop(44, 3, 44)
	var plan := RoutePlan.new()
	plan.points = [_auto_point(41), _auto_point(42), _auto_point(43)]
	var route: TransitRoute = RouteTransitBuilder.build(plan, stops, Callable())
	check(route != null and str(route.stops) == "[41, 42, 43]", "The bus plan becomes a route through three interchanges")
	if route == null:
		return false
	var body: RoadVehicle3D = _vehicle("daimler_1911_bus")
	var feeder := Node.new()
	host.add_child(feeder)
	var transit: PassengerTransitManager = Managers.passenger_transit
	transit.register_route(body, route)
	var feeder_route := TransitRoute.of(EnumInfrDomain.ROAD, false)
	feeder_route.add_visit(42, 0.0)
	feeder_route.add_visit(44, 50.0)
	transit.register_route(feeder, feeder_route)

	var waiting: GoodsInventory = first.get_inventory_view().get_inventory()
	waiting.change_stack(&"passenger", 42, 2)
	waiting.change_stack(&"passenger", 43, 3)
	waiting.change_stack(&"passenger", 44, 1)
	waiting.change_stack(&"passenger", 99, 5)
	var result: PassengerServiceResult = transit.serve_stop(body, first, route, 0)
	check(result.error.is_empty() and result.boarded == 6 and result.completed == 0, "Everyone the routes can carry boards: %s" % result)
	check(waiting.stack_amount(&"passenger", 99) == 5, "Passengers for a place no route reaches keep waiting")

	body.global_position = middle.position - Vector3(4, 0, 0)
	result = transit.serve_stop(body, middle, route, 1)
	check(result.error.is_empty() and result.completed == 2 and result.changing == 1 and result.boarded == 0,
		"At 42 two arrive and one gets off to change to the feeder: %s" % result)
	check(middle.get_inventory_view().get_inventory().stack_amount(&"passenger", 44) == 1,
		"The changing passenger waits at 42 and keeps the destination 44")
	check(body.get_inventory().stack_amount(&"passenger", 43) == 3, "Passengers for 43 stay on")

	body.global_position = last.position - Vector3(4, 0, 0)
	result = transit.serve_stop(body, last, route, 2)
	check(result.error.is_empty() and result.completed == 3 and body.get_inventory().storage.total_passengers == 0,
		"The rest arrive at 43 and the bus is empty: %s" % result)
	check(not transit.serve_stop(body, first, route, 2).error.is_empty(), "A stop of another interchange cannot be served as this visit")

	transit.unregister_route(body)
	transit.unregister_route(feeder)
	feeder.free()
	body.free()
	return true

# The whole path through the executor: a car drives a plan whose two stops serve passengers
# automatically, registers its route while driving and unregisters it when the plan is complete.
func test_physical_auto_passengers() -> bool:
	var origin: RoadStationData = _stop(50, 1, 50)
	var destination: RoadStationData = _stop(51, 3, 51)
	var stock: GoodsInventory = origin.get_inventory_view().get_inventory()
	stock.change_stack(&"passenger", 51, 4)
	stock.change_stack(&"passenger", 77, 2)
	var depot := RoadDepotData.new()
	depot.road_num = road.num
	depot.road_pos = "START"
	var body: RoadVehicle3D = Managers.vehicles.spawn_road_vehicle_at_depot("trabant_601_green", depot)
	check(body != null, "Passenger car spawns for the automatic passenger route")
	if body == null:
		return false
	body.route_plan.points = [_auto_point(50), _auto_point(51)]
	check(body.plan_execution.start(body), "A plan with automatic passenger stops starts")
	check(Managers.passenger_transit.route_of(body) != null and Managers.passenger_transit.is_reachable(50, 51),
		"While driving, the plan counts as a passenger route")
	# Stop waiting once the plan is done: the suite shares one time limit with the other driving test.
	for frame: int in range(2700):
		await tree.physics_frame
		if not body.plan_execution.running:
			break
	check(body.plan_execution.status == "Plan complete", "The car reaches both stops: %s" % body.plan_execution.status)
	check(stock.stack_amount(&"passenger", 51) == 0 and body.get_inventory().storage.total_passengers == 0,
		"All four passengers rode to 51 and finished their trip")
	check(stock.stack_amount(&"passenger", 77) == 2, "Passengers for elsewhere stayed at the stop")
	check(destination.get_inventory_view().get_inventory().storage.total_passengers == 0, "Arrivals leave no one waiting at 51")
	check(Managers.passenger_transit.route_of(body) == null, "A finished plan no longer counts as a passenger route")

	var no_interchange: RoadStationData = _stop(52, 2)
	body.route_plan.points = [_auto_point(51), _auto_point(no_interchange.num)]
	check(not body.plan_execution.start(body) and body.plan_execution.status.contains("interchange"),
		"Automatic passenger service is refused at a stop without an interchange")
	body.free()
	return true

# AUTO stops through the executor: a truck drives from a timber yard to a stop serving a sawmill. It
# loads lumber because the sawmill takes it, unloads it there, and leaves the boards it doesn't take.
# Neither stop belongs to an interchange, which AUTO doesn't need.
func test_physical_auto_freight() -> bool:
	var yard: RoadStationData = _stop(60, 1)
	var mill: RoadStationData = _stop(61, 2)
	var recipe := IndustryType.new("test_sawmill", "Test sawmill", null, 0, TransformedGood.of_dict({"lumber": 1}), TransformedGood.of_dict({"boards": 1}))
	var sawmill := IndustryData.new("test_sawmill", mill.position, recipe)
	industries.append(sawmill)
	mill.connections.connect_industry(sawmill)
	var stock: GoodsInventory = yard.get_inventory_view().get_inventory()
	stock.change_stack(&"lumber", -1, 5)
	stock.change_stack(&"boards", -1, 4)
	var depot := RoadDepotData.new()
	depot.road_num = road.num
	depot.road_pos = "START"
	var body: RoadVehicle3D = Managers.vehicles.spawn_road_vehicle_at_depot("ifa_w50_covered", depot)
	check(body != null, "Truck spawns for the automatic freight route")
	if body == null:
		return false
	var at_yard: RoutePoint = _point(60)
	var at_mill: RoutePoint = _point(61)
	at_yard.service = EnumStopService.AUTO
	at_mill.service = EnumStopService.AUTO
	body.route_plan.points = [at_yard, at_mill]
	check(body.plan_execution.start(body), "A plan of AUTO stops starts: %s" % body.plan_execution.status)
	for frame: int in range(2700):
		await tree.physics_frame
		if not body.plan_execution.running:
			break
	check(body.plan_execution.status == "Plan complete", "The truck reaches both stops: %s" % body.plan_execution.status)
	check(mill.get_inventory_view().get_inventory().get_amount("lumber") == 5, "All lumber arrived at the sawmill stop")
	check(stock.get_amount("lumber") == 0 and body.get_inventory().get_amount("lumber") == 0, "No lumber left at the yard or on the truck")
	check(stock.get_amount("boards") == 4, "Boards nobody on the route takes stay at the yard")
	check(body.plan_execution.last_skipped.is_empty(), "Nothing was skipped: %s" % body.plan_execution.last_skipped)
	body.free()
	return true

func _auto_point(id: int) -> RoutePoint:
	var point: RoutePoint = _point(id)
	point.serve_passengers = true
	return point

# Lines 6e: the player drives a car that runs on a line and serves its stops by hand. Passengers get
# off and on by the line's rules, and the plan moves on past each served stop, so the car would carry
# on from there when the player gets out.
func test_hand_service() -> bool:
	Managers.lines = LineStore.new()
	var first: RoadStationData = _stop(60, 0, 60)
	var second: RoadStationData = _stop(61, 2, 61)
	var depot := RoadDepotData.new()
	depot.road_num = road.num
	depot.road_pos = "START"
	var body: RoadVehicle3D = Managers.vehicles.spawn_road_vehicle_at_depot("trabant_601_green", depot)
	check(body != null, "Passenger car spawns for the hand-served line")
	if body == null:
		return false
	check(HandStopService.serve(body).error.contains("no line"), "A car on no line has no line stops to serve")

	var plan := RoutePlan.new()
	plan.points = [_auto_point(60), _auto_point(61)]
	plan.repeat_route = true
	var ring: TransitLine = Managers.lines.create(EnumInfrDomain.ROAD, plan, "Ring")
	check(LineAssignment.assign(body, ring).is_empty(), "The car goes on the line")
	# The player takes over; frozen so the test car stands perfectly still where it is put.
	body.set_player_driving(true)
	body.freeze = true

	var stock: GoodsInventory = first.get_inventory_view().get_inventory()
	stock.change_stack(&"passenger", 61, 3)
	stock.change_stack(&"passenger", 88, 2)
	body.global_position = first.position - Vector3(4, 0, 0)
	var found: Dictionary = HandStopService.find(body)
	check(found.get("stop") == first and found.get("point") == 0, "At stop 60 the car can serve it: %s" % found)
	var result: PassengerServiceResult = HandStopService.serve(body)
	check(result.error.is_empty() and result.boarded == 3, "The three passengers for 61 get on: %s" % result)
	check(HandStopService.summary(result) == "0 off · 3 on", "The note tells who got on: %s" % HandStopService.summary(result))
	check(stock.stack_amount(&"passenger", 88) == 2, "Passengers the line doesn't take keep waiting")
	check(body.plan_execution.running and body.plan_execution.current_point == 1, "The plan moves on to the next stop")

	# Between the stops nothing is in reach (stops sit at z 0 and z -60, the car at z -30).
	body.global_position = road.nodes[1].position
	var away: PassengerServiceResult = HandStopService.serve(body)
	check(away.error.begins_with("No stop of Ring"), "Away from the line's stops there is nothing to serve")
	check(HandStopService.summary(away) == away.error, "and the note says why")

	body.global_position = second.position - Vector3(4, 0, 0)
	result = HandStopService.serve(body)
	check(result.error.is_empty() and result.completed == 3 and body.get_inventory().storage.total_passengers == 0,
		"At 61 everyone arrives: %s" % result)
	check(body.plan_execution.running and body.plan_execution.current_point == 0, "A repeating line starts over after its last stop")
	check(HandStopService.summary(result) == "3 off · 0 on", "Arrivals count as off")
	check(HandStopService.summary(PassengerServiceResult.new()) == "Nobody gets on or off", "An empty stop says so")

	LineAssignment.release(body)
	check(HandStopService.serve(body).error.contains("no line"), "Released from the line, the car serves no line stops")
	body.free()
	return true

# Lines 6g: taking a hand-driven car off its line opens the doors one last time: everybody gets out
# at the line stop in reach, then the car is the player's own again (off the line, plan stopped).
func test_hand_leave_line() -> bool:
	Managers.lines = LineStore.new()
	var first: RoadStationData = _stop(62, 0, 62)
	var second: RoadStationData = _stop(63, 2, 63)
	var depot := RoadDepotData.new()
	depot.road_num = road.num
	depot.road_pos = "START"
	var body: RoadVehicle3D = Managers.vehicles.spawn_road_vehicle_at_depot("trabant_601_green", depot)
	check(body != null, "Passenger car spawns for leaving a line")
	if body == null:
		return false
	var plan := RoutePlan.new()
	plan.points = [_auto_point(62), _auto_point(63)]
	plan.repeat_route = true
	var ring: TransitLine = Managers.lines.create(EnumInfrDomain.ROAD, plan, "Ring")
	LineAssignment.assign(body, ring)
	body.set_player_driving(true)
	body.freeze = true
	first.get_inventory_view().get_inventory().change_stack(&"passenger", 63, 3)
	body.global_position = first.position - Vector3(4, 0, 0)
	check(HandStopService.serve(body).boarded == 3, "Three passengers for 63 board at 62")

	# With people on board, the car can't leave the line between stops.
	body.global_position = road.nodes[1].position
	var refused: PassengerServiceResult = HandStopService.leave_line(body)
	check(refused.error.begins_with("Stop at a stop of Ring") and body.line_num == ring.num and body.plan_execution.running,
		"Between stops, leaving with passengers is refused and nothing changes: %s" % refused.error)

	# At the next stop everyone gets out: here it is their target, so they arrive.
	body.global_position = second.position - Vector3(4, 0, 0)
	var result: PassengerServiceResult = HandStopService.leave_line(body)
	check(result.error.is_empty() and result.completed == 3 and body.get_inventory().storage.total_passengers == 0,
		"Everybody gets out at 63: %s" % result)
	check(body.line_num == 0 and not body.plan_execution.running and body.plan_execution.status == "Taken off Ring",
		"The car is off the line and its plan stopped, so it stays with the player")
	check(Managers.passenger_transit.route_of(body) == null, "Its route no longer counts for passengers")
	check(HandStopService.leave_line(body).error.contains("no line"), "A car on no line has nothing to leave")

	# Passengers who are not at their target wait at the stop for another way.
	LineAssignment.assign(body, ring)
	body.set_player_driving(true)
	body.global_position = first.position - Vector3(4, 0, 0)
	first.get_inventory_view().get_inventory().change_stack(&"passenger", 63, 2)
	HandStopService.serve(body)
	result = HandStopService.leave_line(body)
	check(result.error.is_empty() and result.changing == 2 and first.get_inventory_view().get_inventory().stack_amount(&"passenger", 63) == 2,
		"Taken off right after boarding, the two get out again and keep waiting for 63: %s" % result)

	# An empty car leaves anywhere.
	LineAssignment.assign(body, ring)
	body.set_player_driving(true)
	body.global_position = road.nodes[1].position
	check(HandStopService.leave_line(body).error.is_empty() and body.line_num == 0, "An empty car can leave the line anywhere")
	body.free()
	return true

# Lines 7b: waiting passengers give up over time, except those whose only way is an empty line.
func test_send_home() -> bool:
	Managers.lines = LineStore.new()
	var origin: RoadStationData = _stop(70, 0, 70)
	_stop(71, 2, 71)
	_stop(72, 3, 72)
	var transit: PassengerTransitManager = Managers.passenger_transit
	# A bus runs 70 -> 71; the line 71 -> 72 has no vehicle yet.
	var bus := Node.new()
	host.add_child(bus)
	var bus_route := TransitRoute.of(EnumInfrDomain.ROAD, false)
	bus_route.add_visit(70, 0.0)
	bus_route.add_visit(71, 60.0)
	bus_route.close(0.0)
	transit.register_route(bus, bus_route)
	var plan := RoutePlan.new()
	plan.points = [_auto_point(71), _auto_point(72)]
	Managers.lines.create(EnumInfrDomain.ROAD, plan, "Harbour")
	check(transit.is_reachable(70, 72) and not transit.running_network().is_reachable(70, 72),
		"72 is reachable only with the empty line")

	var stock: GoodsInventory = origin.interchange.inventory
	stock.change_stack(&"passenger", 71, 20)
	stock.change_stack(&"passenger", 72, 20)
	var heard: Array[Array] = []
	var listener := func(interchange: InterchangeData, target: int, amount: int) -> void: heard.append([interchange.num, target, amount])
	SignalBus.passengers_gave_up.connect(listener)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var interchanges: Array[InterchangeData] = [origin.interchange]

	check(StationGoodsSpawner.send_home(interchanges, transit, 0.0, rng) == 0, "No time passed, nobody leaves")
	# A very long wait: everybody with normal patience is gone.
	var gone: int = StationGoodsSpawner.send_home(interchanges, transit, 1.0e6, rng)
	check(gone == 20 and stock.stack_amount(&"passenger", 71) == 0, "All 20 for 71 gave up: %d" % gone)
	check(stock.stack_amount(&"passenger", 72) == 20, "The 20 whose way needs the empty line keep waiting")
	check(heard.size() == 1 and heard[0] == [70, 71, 20], "Giving up is announced per row: %s" % str(heard))

	# Once the empty line is gone, the passengers for 72 have nothing to wait for either.
	for line: TransitLine in Managers.lines.get_all():
		Managers.lines.remove(line.num)
	check(StationGoodsSpawner.send_home(interchanges, transit, 1.0e6, rng) == 20 and stock.stack_amount(&"passenger", 72) == 0,
		"Without the promised line they give up too")
	SignalBus.passengers_gave_up.disconnect(listener)
	transit.unregister_route(bus)
	bus.free()
	return true

# Lines 7c: a town counts the passengers picked up at its stops and those who gave up waiting there.
func test_town_satisfaction() -> bool:
	var origin: RoadStationData = _stop(80, 0, 80)
	var destination: RoadStationData = _stop(81, 2, 81)
	var town := TownData.new()
	origin.interchange.connected_town = town
	check(town.satisfaction() == -1.0, "No passengers yet, nothing to judge")
	# The session wires these in WorldServicesCoordinator; the test listens itself.
	SignalBus.passengers_boarded.connect(TownSatisfaction.count_boarded)
	SignalBus.passengers_gave_up.connect(TownSatisfaction.count_gave_up)

	var plan := RoutePlan.new()
	plan.points = [_auto_point(80), _auto_point(81)]
	var route: TransitRoute = RouteTransitBuilder.build(plan, stops, Callable())
	var body: RoadVehicle3D = _vehicle("daimler_1911_bus")
	var transit: PassengerTransitManager = Managers.passenger_transit
	transit.register_route(body, route)
	var stock: GoodsInventory = origin.interchange.inventory
	stock.change_stack(&"passenger", 81, 3)
	stock.change_stack(&"passenger", 99, 1)
	body.global_position = origin.position - Vector3(4, 0, 0)
	var result: PassengerServiceResult = transit.serve_stop(body, origin, route, 0)
	check(result.boarded == 3 and town.picked_up == 3, "Three boarded at the town's stop: %d" % town.picked_up)

	# The one for 99 (no route) waits a very long time and gives up.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	StationGoodsSpawner.send_home([origin.interchange] as Array[InterchangeData], transit, 1.0e6, rng)
	check(town.gave_up == 1 and is_equal_approx(town.satisfaction(), 0.75), "One gave up: 3 of 4 served, 75 %%: %f" % town.satisfaction())

	# Arriving at 81 is no pickup, and 81 belongs to no town: nothing more is counted.
	body.global_position = destination.position - Vector3(4, 0, 0)
	transit.serve_stop(body, destination, route, 1)
	check(town.picked_up == 3 and town.gave_up == 1, "Arrivals count for nobody")
	check(TownSatisfaction.town_of_stock(stock, Managers.interchanges.interchanges) == town
		and TownSatisfaction.town_of_stock(GoodsInventory.new(), Managers.interchanges.interchanges) == null,
		"A stop's stock leads to its interchange's town")

	SignalBus.passengers_boarded.disconnect(TownSatisfaction.count_boarded)
	SignalBus.passengers_gave_up.disconnect(TownSatisfaction.count_gave_up)
	transit.unregister_route(body)
	body.free()
	return true
