extends RefCounted

var tree: SceneTree
var host: Node3D
var passed: int = 0
var failures: int = 0
var stops: Array[AbstractStation] = []
var interchange: InterchangeData
var destination_interchange: InterchangeData

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	var old_road_stops: RoadStopsLoader = Managers.road_stops
	var old_stations: StationsHolder = Managers.stations
	var old_catalog: InterchangesLoader = Managers.interchanges
	var old_map: MapData = GlobalState.loaded_map
	var old_houses: Array[Residence3D] = GlobalState.res_bld_containers.duplicate()
	var old_data: Array[ResidenceBuildingData] = GlobalState.res_blds.duplicate()
	var old_number: int = Residence3D.last_bld_num
	_setup()

	# An aborted test counts as a failure, while cleanup still restores all globals.
	for test: StringName in [&"test_weighted_choice", &"test_trip_planning", &"test_failed_trips", &"test_unserved_trips", &"test_direct_spawning"]:
		if call(test) != true:
			check(false, "%s aborted" % test)
	host.free()
	Managers.interchanges = old_catalog
	Managers.road_stops = old_road_stops
	Managers.stations = old_stations
	GlobalState.loaded_map = old_map
	GlobalState.res_bld_containers = old_houses
	GlobalState.res_blds = old_data
	Residence3D.last_bld_num = old_number
	print("Passenger spawning tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

# Use actual bus/rail inventory views, including valid physical stop ID zero.
func _setup() -> void:
	host = Node3D.new()
	tree.root.add_child(host)
	Managers.road_stops = RoadStopsLoader.new()
	Managers.stations = StationsHolder.new()
	host.add_child(Managers.road_stops)
	host.add_child(Managers.stations)
	Managers.interchanges = InterchangesLoader.new()
	host.add_child(Managers.interchanges)
	interchange = InterchangeData.new()
	interchange.num = 999
	interchange.interchange_name = "Origin"
	destination_interchange = InterchangeData.new()
	destination_interchange.num = 1000
	destination_interchange.interchange_name = "Destination"
	Managers.interchanges.interchanges.assign([interchange, destination_interchange])
	var road := RoadStationData.new(0, "Road stop")
	road.interchange = interchange
	road.hide_building = true
	var road_view: BusStop3D = load("res://scenes/subscenes/infr/station/bus_stop_3d.tscn").instantiate()
	road_view.station = road
	Managers.road_stops.add_child(road_view)
	Managers.road_stops.containers_by_num[0] = road_view
	var rail := RailStationData.new(17, "Rail stop")
	rail.interchange = destination_interchange
	var rail_view: RailStation3D = load(StationsHolder.STATION_3D_SCENE_PATH).instantiate()
	rail_view.station = rail
	Managers.stations.add_child(rail_view)
	stops = [road, rail]
	interchange.stops.assign([road])
	destination_interchange.stops.assign([rail])

func _house(first: int, second: int, stop: AbstractStation = null) -> Residence3D:
	var type := ResBldType.new("test_house", "Test house", 0)
	type.pops = [first, second]
	var view := Residence3D.new()
	view.res_bld_obj = ResidenceBuildingData.new(1, type)
	if stop != null:
		view.res_bld_obj.connected_interchange = stop.interchange
		view.res_bld_obj.reachable_stops = [stop]
	host.add_child(view)
	return view

# Match exact seeded ticket draws, avoiding a probabilistic/flaky frequency test.
func test_weighted_choice() -> bool:
	var small: Residence3D = _house(1, 2)
	var large: Residence3D = _house(4, 5)
	var empty: Residence3D = _house(0, 0)
	var planner := PassengerTripPlanner.new()
	planner.refresh([small, large, empty])
	planner.random.seed = 12345
	var expected := RandomNumberGenerator.new()
	expected.seed = 12345
	for draw: int in range(16):
		var house: ResidenceBuildingData = small.res_bld_obj if expected.randi_range(0, 11) < 3 else large.res_bld_obj
		check(planner.choose_residence() == house, "Draw uses the sum of both population groups as its exact weight")
	check(planner.choose_residence(small.res_bld_obj) == large.res_bld_obj, "Origin exclusion retains other residence weights")
	check(planner._choices.size() == 2, "Disconnected houses remain in the draw; empty houses do not")
	planner.refresh([empty])
	check(planner.choose_residence() == null and planner.plan() == null, "Zero total population safely discards the attempt")
	var before_removal: Array[Residence3D] = [small, large]
	large.free()
	planner.refresh(before_removal)
	check(planner.choose_residence() == small.res_bld_obj, "Removed residence views are ignored on refresh")
	return true

# Pick a reproducible origin for connection-rejection tests, then reset the RNG.
func _choose_origin(planner: PassengerTripPlanner, wanted: ResidenceBuildingData) -> void:
	for seed_value: int in range(64):
		planner.random.seed = seed_value
		if planner.choose_residence() == wanted:
			planner.random.seed = seed_value
			return
	check(false, "Fixture could not select its requested origin")

# Every plan resolves live access points; failed destinations are never rerolled.
func test_trip_planning() -> bool:
	var origin: Residence3D = _house(2, 1, stops[0])
	var destination: Residence3D = _house(5, 2, stops[1])
	var planner := PassengerTripPlanner.new()
	planner.refresh([origin, destination])
	_choose_origin(planner, origin.res_bld_obj)
	var request: PassengerSpawnRequest = planner.plan()
	check(request != null and request.origin_stop == stops[0] and request.destination_interchange == destination_interchange, "A road origin can target an interchange served by rail")
	check(request.origin_residence_num == origin.num and request.destination_residence_num == destination.num, "Trip DTO keeps its distinct origin and target residence IDs")
	check(request.destination_interchange.num == 1000, "Target identity uses the interchange ID")

	destination.res_bld_obj.reachable_stops.clear()
	_choose_origin(planner, origin.res_bld_obj)
	var expected := RandomNumberGenerator.new()
	expected.state = planner.random.state
	expected.randi_range(0, 9)
	expected.randi_range(0, 6)
	check(planner.plan() == null, "Unconnected target residence discards the passenger")
	check(planner.random.state == expected.state, "Rejected target consumes exactly one destination draw without retrying")
	_choose_origin(planner, destination.res_bld_obj)
	check(planner.plan() == null, "Unconnected origin also discards the attempt")

	# Even distinct physical stops must not create a trip within one interchange.
	destination.res_bld_obj.reachable_stops = [stops[1]]
	stops[1].interchange = interchange
	check(planner.plan() == null, "Trips between stops in the same interchange are skipped")
	stops[1].interchange = destination_interchange
	planner.refresh([origin])
	check(planner.plan() == null, "A lone residence cannot create a trip to itself")
	return true

# A trip that can't start says who wanted to go where and what was missing.
func test_failed_trips() -> bool:
	var near: Residence3D = _house(2, 1, stops[0])
	var lonely: Residence3D = _house(5, 2)
	var remote: Residence3D = _house(3, 3)
	var planner := PassengerTripPlanner.new()
	planner.refresh([near, lonely])
	_choose_origin(planner, near.res_bld_obj)
	check(planner.plan() == null and planner.failure == UnservedTrip.Reason.NO_STATION_TO
		and planner.origin == near.res_bld_obj and planner.destination == lonely.res_bld_obj, "No station at the target")
	_choose_origin(planner, lonely.res_bld_obj)
	check(planner.plan() == null and planner.failure == UnservedTrip.Reason.NO_STATION_FROM
		and planner.origin == lonely.res_bld_obj and planner.destination == near.res_bld_obj, "No station at home; the target is known all the same")
	planner.refresh([lonely, remote])
	check(planner.plan() == null and planner.failure == UnservedTrip.Reason.NO_STATION, "No station at either end")

	var neighbour: Residence3D = _house(1, 1, stops[0])
	planner.refresh([near, neighbour])
	check(planner.plan() == null and planner.failure == UnservedTrip.Reason.NONE, "Neighbours of one station walk: no failed trip")
	planner.refresh([near])
	check(planner.plan() == null and planner.failure == UnservedTrip.Reason.NONE, "Nobody else to visit: no failed trip")

	# The spawner announces it, and also a trip that finds the stop full.
	var heard: Array[int] = []
	var listener := func(_origin: ResidenceBuildingData, _destination: ResidenceBuildingData, reason: int) -> void: heard.append(reason)
	SignalBus.trip_failed.connect(listener)
	var spawner := StationGoodsSpawner.new()
	spawner.has_map_selected = true
	GlobalState.loaded_map = MapData.new()
	GlobalState.res_bld_containers = [lonely, remote]
	check(not spawner.spawn_rnd_passenger() and heard == ([UnservedTrip.Reason.NO_STATION] as Array[int]), "The missing stations are announced: %s" % [heard])
	var other_end: Residence3D = _house(2, 2, stops[1])
	GlobalState.res_bld_containers = [near, other_end]
	for end: InterchangeData in [interchange, destination_interchange]:
		end.inventory.amount_max = 0.0
	check(not spawner.spawn_rnd_passenger() and heard.back() == UnservedTrip.Reason.STOP_FULL, "A full stop is announced: %s" % [heard])
	for end: InterchangeData in [interchange, destination_interchange]:
		end.inventory.amount_max = 60.0
	check(spawner.spawn_rnd_passenger() and heard.size() == 2, "A trip that starts announces nothing")
	for end: InterchangeData in [interchange, destination_interchange]:
		for row: InventoryStack in end.inventory.stacks(true):
			end.inventory.change_stack(row.good_key, row.destination_interchange, -row.amount)
	SignalBus.trip_failed.disconnect(listener)
	spawner.free()
	for house: Residence3D in [near, lonely, remote, neighbour, other_end]:
		house.free()
	return true

# UnservedTrips adds failed trips up per pair of towns and reason, tells a missing line from a long wait, and
# forgets them after a few days.
func test_unserved_trips() -> bool:
	var old_clock: GameClock = Managers.clock
	var old_transit: PassengerTransitManager = Managers.passenger_transit
	Managers.clock = GameClock.new()
	var transit := PassengerTransitManager.new()
	transit.lines = LineStore.new()
	host.add_child(transit)
	Managers.passenger_transit = transit
	var barth: TownData = TownData.of("Barth", Vector2.ZERO)
	var velgast: TownData = TownData.of("Velgast", Vector2.ZERO)
	var aniva: TownData = TownData.of("Aniva", Vector2.ZERO)
	interchange.connected_town = barth
	destination_interchange.connected_town = velgast
	Managers.interchanges.by_num = {interchange.num: interchange, destination_interchange.num: destination_interchange}
	var trips := UnservedTrips.new()

	trips.count_gave_up(interchange, destination_interchange.num, 2)
	trips.count_gave_up(interchange, destination_interchange.num, 1)
	var bus := Node.new()
	host.add_child(bus)
	var route := TransitRoute.of(EnumInfrDomain.ROAD, false)
	route.add_visit(interchange.num, 0.0)
	route.add_visit(destination_interchange.num, 60.0)
	route.close(0.0)
	transit.register_route(bus, route)
	trips.count_gave_up(interchange, destination_interchange.num, 5)
	trips.count_gave_up(interchange, 4711, 9)
	var all: Array[UnservedTrip] = trips.get_all()
	check(all.size() == 2 and all[0].amount() == 5 and all[0].reason == UnservedTrip.Reason.WAITED, "With a bus they waited too long; most passengers first")
	check(all.size() == 2 and all[1].amount() == 3 and all[1].reason == UnservedTrip.Reason.NO_LINE
		and all[1].from == barth and all[1].to == velgast, "Before it, no line went there; a removed station counts nowhere")

	GlobalState.towns.append_array([barth, aniva] as Array[TownData])
	var home: Residence3D = _house(1, 0)
	home.res_bld_obj.town_num = aniva.num
	var target: Residence3D = _house(1, 0)
	target.res_bld_obj.town_num = barth.num
	trips.count_failed(home.res_bld_obj, target.res_bld_obj, UnservedTrip.Reason.NO_STATION_FROM)
	var of_aniva: Array[UnservedTrip] = trips.get_all(aniva)
	check(of_aniva.size() == 1 and of_aniva[0].from == aniva and of_aniva[0].to == barth, "Filtered by the town it starts in")
	check(trips.get_all(barth).size() == 3 and trips.get_all(velgast).size() == 2, "Filtered by the town at either end")

	Managers.clock.skip_minutes(GameClock.MINUTES_PER_DAY * (UnservedTrips.KEEP_DAYS - 1))
	trips.count_gave_up(interchange, destination_interchange.num, 1)
	check(trips.get_all()[0].amount() == 6, "Days are added up: %d" % trips.get_all()[0].amount())
	Managers.clock.skip_minutes(GameClock.MINUTES_PER_DAY)
	all = trips.get_all()
	check(all.size() == 1 and all[0].amount() == 1, "The first day is forgotten, the later one still counts")

	GlobalState.towns.erase(barth)
	GlobalState.towns.erase(aniva)
	interchange.connected_town = null
	destination_interchange.connected_town = null
	Managers.interchanges.by_num = {}
	transit.unregister_route(bus)
	bus.free()
	home.free()
	target.free()
	Managers.clock.free()
	Managers.clock = old_clock
	Managers.passenger_transit = old_transit
	transit.free()
	return true

# Exercise the actual timer callback and verify direct destination-aware stock.
func test_direct_spawning() -> bool:
	var a: Residence3D = _house(2, 1, stops[0])
	var b: Residence3D = _house(4, 2, stops[1])
	GlobalState.res_bld_containers = [a, b]
	GlobalState.loaded_map = MapData.new()
	var spawner := StationGoodsSpawner.new()
	var timer := Timer.new()
	timer.name = "SpawnPassengersTimer"
	spawner.add_child(timer)
	host.add_child(spawner)
	check(not spawner.spawn_rnd_passenger(), "Spawning waits for map selection")
	spawner._on_map_selected(GlobalState.loaded_map)
	check(spawner.spawn_rnd_passenger(), "Connected trip spawns successfully")
	# Old stock may already be waiting at its own destination.
	var origin_stock: GoodsInventory = interchange.inventory
	var destination_stock: GoodsInventory = destination_interchange.inventory
	origin_stock.change_stack(&"passenger", interchange.num, 3)
	timer.timeout.emit()
	check(origin_stock.stack_amount(&"passenger", interchange.num) == 0, "The timer removes passengers already waiting at their destination")
	check(origin_stock.storage.total_passengers + destination_stock.storage.total_passengers == 2, "Two attempts create exactly two travellers")
	check(origin_stock.stack_amount(&"passenger") == 0 and destination_stock.stack_amount(&"passenger") == 0, "New travellers have assigned destinations")
	check(origin_stock.stack_amount(&"passenger", destination_interchange.num) + destination_stock.stack_amount(&"passenger", interchange.num) == 2, "Both directions store the destination interchange ID")

	var request := PassengerSpawnRequest.new(a.res_bld_obj, b.res_bld_obj, stops[0], destination_interchange)
	_check_spawn_capacity(spawner, request, origin_stock)
	check(not spawner.spawn_passenger(null), "Discarded plans have no fallback spawn")
	stops[1].get_inventory_view().free()
	check(not spawner.spawn_passenger(request), "A removed destination view cannot leave an orphan passenger")
	return true

func _check_spawn_capacity(spawner: StationGoodsSpawner, request: PassengerSpawnRequest, origin_stock: GoodsInventory) -> void:
	var target_stock: GoodsInventory = request.destination_interchange.inventory
	var destination_capacity: float = target_stock.amount_max
	target_stock.amount_max = 0.0
	check(spawner.spawn_passenger(request), "Full destination inventory does not block spawning at the origin")
	target_stock.amount_max = destination_capacity

	var previous_capacity: float = origin_stock.amount_max
	origin_stock.amount_max = origin_stock.storage.total_passengers + 2
	var cargo_added: float = origin_stock.amount_max - origin_stock.used_capacity(false)
	origin_stock.add(&"coal", cargo_added)
	check(spawner.spawn_passenger(request), "A full cargo allowance does not prevent passenger spawning")
	origin_stock.remove(&"coal", cargo_added)
	var before: float = origin_stock.storage.total_passengers
	origin_stock.amount_max = before
	check(not spawner.spawn_passenger(request) and origin_stock.storage.total_passengers == before, "Full origin rejects a spawn without changing stock")
	origin_stock.amount_max = previous_capacity

	var origin_component: InventoryContainer = InventoryContainer.find_on(stops[0].get_inventory_view())
	origin_component.accepted_categories = [BaseGoodsType.ResourceCategory.FREIGHT]
	check(not spawner.spawn_passenger(request), "Origin category restrictions are respected")
	origin_component.accepted_categories.clear()
