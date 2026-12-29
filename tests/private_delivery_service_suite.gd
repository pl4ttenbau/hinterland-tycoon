extends RefCounted

const FixedPrices = preload("res://tests/fixed_prices.gd")
## PrivateDeliveryService: when the industries send a truck, and which one does. The drives themselves are tested in
## industry_truck_run; here the trucks only leave.

const METRES: Array[float] = [0.0, 100.0, 200.0, 300.0, 400.0]

var passed: int = 0
var failures: int = 0
var host: Node3D
var road: RoadData
var service: PrivateDeliveryService
var views: Array[Industry3D] = []
## Industries hold their connection weakly, so the suite keeps the interchanges alive.
var interchanges: Array[InterchangeData] = []

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(tree: SceneTree) -> int:
	GameTypes.ensure_initialized()
	FixedPrices.apply()
	var old_roads: RoadsLoader = Managers.roads
	var old_vehicles: VehiclePlacer = Managers.vehicles
	var old_industries: IndustrySpawner = Managers.industries
	var old_clock: GameClock = Managers.clock
	host = Node3D.new()
	tree.root.add_child(host)
	Managers.roads = RoadsLoader.new()
	Managers.vehicles = VehiclePlacer.new()
	Managers.industries = IndustrySpawner.new()
	Managers.clock = GameClock.new()
	for node: Node in [Managers.roads, Managers.vehicles, Managers.industries]:
		host.add_child(node)
	var definition := {"num": 100, "type": "rural_road", "autosmooth": false, "points": []}
	for metres: float in METRES:
		definition.points.append({"pos": [0, 0, -metres]})
	road = RoadMapper.road_from_data_json(definition)
	road.build_curve()
	Managers.roads.storage._list.append(road)
	Managers.roads.storage._by_id[100] = road
	var view: RoadWay3D = RoadWay3D.of(road)
	Managers.roads.add_child(view)
	Managers.roads.storage.add_container(view)
	for frame: int in range(4):
		await tree.process_frame

	for test: StringName in [&"test_sends_one", &"test_draws_again", &"test_one_per_target", &"test_fetches", &"test_weight", &"test_limit", &"test_clock"]:
		service = PrivateDeliveryService.new()
		service.random.seed = 7
		if call(test) != true:
			check(false, "%s aborted" % test)
		_clear()

	Managers.clock.free()
	host.free()
	Managers.roads = old_roads
	Managers.vehicles = old_vehicles
	Managers.industries = old_industries
	Managers.clock = old_clock
	print("Private delivery service tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

func _clear() -> void:
	for truck: RoadVehicle3D in Managers.vehicles.hired_trucks.duplicate():
		truck.free()
	Managers.vehicles.hired_trucks.clear()
	service.free()
	for view: Industry3D in views:
		Managers.industries.storage.remove_runtime_industry(view)
		view.free()
	views.clear()
	interchanges.clear()

## An industry at road node `node`, with a storage of its own for 60 units.
func _industry(label: String, node: int, requires: Dictionary, produces: Dictionary) -> Industry3D:
	var recipe := IndustryType.new(label, label, null, 0, RecipeItem.of_dict(requires), RecipeItem.of_dict(produces))
	var industry := IndustryData.new(label, road.nodes[node].position, recipe)
	industry.road_exit = road.nodes[node]
	var interchange := InterchangeData.new()
	interchange.connections.connect_industry(industry)
	interchange.inventory.amount_max = 60.0
	interchanges.append(interchange)
	var view := Industry3D.new()
	view.industry = industry
	Managers.industries.storage.add_container(view)
	views.append(view)
	return view

func _sawmill(node: int, boards: float) -> Industry3D:
	var view: Industry3D = _industry("Sawmill %d" % node, node, {}, {"boards": 1})
	if boards > 0.0:
		view.get_inventory().add(&"boards", boards)
	return view

func _yard(node: int) -> Industry3D:
	return _industry("Yard %d" % node, node, {"boards": 1}, {})

## The one sawmill sends to the one yard; its next truck has to wait until this one is gone.
func test_sends_one() -> bool:
	check(service.send_one() == null, "Without industries there is nothing to send")
	var mill: Industry3D = _sawmill(0, 50.0)
	var yard: Industry3D = _yard(4)
	var drive: IndustryTruckRun = service.send_one()
	check(drive != null and drive.trip.sender == mill and drive.trip.target == yard, "The sawmill sends a truck to the yard")
	if drive == null:
		return true
	check(mill.get_inventory().get_amount("boards") == 38.0, "It is loaded")
	check(service.send_one() == null, "One truck per industry at a time")
	drive.vehicle.free()
	check(service.send_one() != null, "When it is gone, the next can leave")
	return true

## A rich industry with nothing to send doesn't use up the turn.
func test_draws_again() -> bool:
	_sawmill(0, 0.0).industry.wealth = 100_000_000.0
	var small: Industry3D = _sawmill(1, 50.0)
	_yard(4)
	var drive: IndustryTruckRun = service.send_one()
	check(drive != null and drive.trip.sender == small, "The small one sends instead")
	return true

## A yard that a truck is on its way to gets no second one.
func test_one_per_target() -> bool:
	_sawmill(0, 50.0)
	_sawmill(1, 50.0)
	_yard(3)
	check(service.send_one() != null and service.send_one() == null, "One truck for the one yard")
	var other: Industry3D = _yard(4)
	var drive: IndustryTruckRun = service.send_one()
	check(drive != null and drive.trip.target == other, "The other sawmill sends to the other yard")
	return true

## A sawmill without money can't send its boards, but a yard with money has them fetched.
func test_fetches() -> bool:
	var mill: Industry3D = _sawmill(0, 50.0)
	var yard: Industry3D = _yard(4)
	mill.industry.wealth = 0.0
	check(service.send_one() == null, "The yard can't afford them yet")
	yard.industry.wealth = 20_000.0
	var drive: IndustryTruckRun = service.send_one()
	check(drive != null and drive.trip.fetched and drive.trip.sender == mill and drive.trip.target == yard, "Now it orders a truck")
	check(service.send_one() == null, "and no second one while that is on its way")
	return true

## Ten times as rich is ten times as likely; without money there is no chance.
func test_weight() -> bool:
	var poor: Industry3D = _sawmill(0, 0.0)
	var rich: Industry3D = _sawmill(1, 0.0)
	var broke: Industry3D = _sawmill(2, 0.0)
	poor.industry.wealth = 1000.0
	rich.industry.wealth = 10_000.0
	broke.industry.wealth = 0.0
	var times: Dictionary = {poor: 0, rich: 0, broke: 0}
	for turn: int in range(2200):
		times[service.draw(views)] += 1
	check(times[broke] == 0, "Never the one without money")
	check(times[poor] > 140 and times[poor] < 260, "The poor one about 200 times of 2,200: %d" % times[poor])
	check(times[rich] == 2200 - times[poor], "else the rich one")
	check(service.draw([broke] as Array[Industry3D]) == null and service.draw([] as Array[Industry3D]) == null, "Nobody to draw")
	return true

func test_limit() -> bool:
	_sawmill(0, 50.0)
	_yard(4)
	var others: Array[RoadVehicle3D] = []
	for index: int in range(PrivateDeliveryService.MAX_TRUCKS):
		others.append(RoadVehicle3D.new())
	Managers.vehicles.hired_trucks.assign(others)
	check(service.send_one() == null, "Enough trucks on the road")
	Managers.vehicles.hired_trucks.clear()
	check(service.send_one() != null, "With the road free again, one leaves")
	for other: RoadVehicle3D in others:
		other.free()
	return true

## About every two game hours; the first after the same wait.
func test_clock() -> bool:
	_sawmill(0, 50.0)
	_yard(4)
	var trucks: Array[RoadVehicle3D] = Managers.vehicles.hired_trucks
	service._process(0.0)
	Managers.clock.skip_minutes(PrivateDeliveryService.MIN_WAIT_MINUTES - 1.0)
	service._process(0.0)
	check(trucks.is_empty(), "Too early")
	Managers.clock.skip_minutes(PrivateDeliveryService.MAX_WAIT_MINUTES - PrivateDeliveryService.MIN_WAIT_MINUTES + 2.0)
	service._process(0.0)
	check(trucks.size() == 1, "Now a truck leaves")
	trucks[0].free()
	service._process(0.0)
	check(trucks.is_empty(), "The next has to wait again")
	Managers.clock.skip_minutes(PrivateDeliveryService.MAX_WAIT_MINUTES + 1.0)
	service._process(0.0)
	check(trucks.size() == 1, "Then it leaves too")
	return true
