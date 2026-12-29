extends RefCounted

const FixedPrices = preload("res://tests/fixed_prices.gd")

## Stands in for a vehicle: has an account like RoadVehicle3D and Train3D. Stops and bags here have one too, but
## nothing is ever booked on theirs.
class AccountNode extends Node3D:
	var account := TransportAccount.new()

var tree: SceneTree
var passed: int = 0
var failures: int = 0
var host: Node3D

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	FixedPrices.apply()
	host = Node3D.new()
	tree.root.add_child(host)

	var test_cases: Array[StringName] = [
		&"test_components",
		&"test_warehouse_stock_isolation",
		&"test_transfers",
		&"test_passengers",
		&"test_separate_capacity",
		&"test_manual_passenger_arrival",
		&"test_cargo_income",
		&"test_passenger_income_signal",
		&"test_passenger_fares_by_distance",
		&"test_putting_back_is_no_delivery",
		&"test_selling",
		&"test_shops_pay",
		&"test_neighbours_pay",
		&"test_shop_sales",
		&"test_vehicle_account",
		&"test_owners",
		&"test_capacity_in_one_place",
		&"test_owner_entity_types",
		&"test_inventory_roles",
		&"test_container_capacity_and_sharing",
		&"test_inventory_parts",
		&"test_held_changes",
		&"test_goods_transaction",
		&"test_access_group",
		&"test_stock_changed",
		&"test_vehicle_dialog",
	]
	for test: StringName in test_cases:
		if await call(test) != true:
			check(false, "%s aborted" % test)

	host.free()
	print("Inventory transfer tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

func endpoint(label: String, capacity: float = 10) -> InventoryEndpoint:
	var owner := AccountNode.new()
	owner.name = label
	var component := InventoryContainer.new()
	component.capacity_override = capacity
	owner.add_child(component)
	host.add_child(owner)
	return InventoryEndpoint.from_node(owner)

# Components work on ordinary nodes and retain explicitly authored resource capacities.
func test_components() -> bool:
	var source: InventoryEndpoint = endpoint("Crate")
	var target: InventoryEndpoint = endpoint("OtherCrate")
	check(source.available() and source.inventory() != target.inventory(), "Components own independent inventory data")
	check(source.component().accepts(&"coal") and source.component().free_capacity() == 10, "Empty category filter accepts cargo")
	var component := InventoryContainer.new()
	component.inventory = GoodsInventory.new()
	component.inventory.amount_max = 37
	host.add_child(component)
	check(component.get_inventory().amount_max == 37, "Inherited capacity is retained")
	component.capacity_override = 0
	check(component.get_inventory().amount_max == 0 and component.free_capacity() == 0, "Zero override means no capacity")
	check(InventoryContainer.find_on(null) == null, "Missing entity is safely rejected")
	return true

# Packed scene instances must isolate the stock inside their inventory resources.
func test_warehouse_stock_isolation() -> bool:
	# Use the real scene to exercise its authored inventory. Keep both instances
	# outside the tree so industry startup and production cannot change the stock.
	var warehouse: PackedScene = load("res://assets/meshes/industry/warehouse_1/warehouse_1.tscn")
	var first_warehouse: Node = warehouse.instantiate()
	var second_warehouse: Node = warehouse.instantiate()
	var first_inventory: GoodsInventory = InventoryContainer.find_on(first_warehouse).get_inventory()
	var second_inventory: GoodsInventory = InventoryContainer.find_on(second_warehouse).get_inventory()

	# Compare against the authored starting amount so the scene can ship with stock.
	var second_coal_before: float = second_inventory.get_amount("coal")
	var stock_added: bool = first_inventory.add("coal", 7)

	check(stock_added, "Adding stock to the first warehouse succeeds")
	check(second_inventory.get_amount("coal") == second_coal_before, "Warehouse instances keep independent stock")

	first_warehouse.free()
	second_warehouse.free()
	return true

# Reject every invalid transaction before mutating either endpoint or emitting signals.
func test_transfers() -> bool:
	var source: InventoryEndpoint = endpoint("Source")
	var target: InventoryEndpoint = endpoint("Target", 2)
	source.inventory().add("coal", 5)
	var stack := InventoryStack.new(&"coal", 5)
	var notifications: Array[int] = [0]
	source.inventory().goods_change.connect(func():
		notifications[0] += 1
		check(target.inventory().get_amount("coal") == 2, "Observers see both inventories after mutation"))

	for amount: float in [-1.0, 0.0, NAN, INF, 3.0, 6.0]:
		check(not InventoryTransferService.transfer(source, target, stack, amount).is_empty(), "Invalid quantity or capacity is rejected")
	check(source.inventory().get_amount("coal") == 5 and target.inventory().amount_used == 0 and notifications[0] == 0, "Rejected transfers leave stock and signals unchanged")
	check(not InventoryTransferService.validate(source, source, stack, 1).is_empty(), "Same inventory is rejected")
	(target._anchor.get_ref() as Node3D).position.x = 21
	check(InventoryTransferService.maximum(source, target, stack) == 0, "Distant inventories cannot transfer")
	(target._anchor.get_ref() as Node3D).position.x = 0
	target.component().accepted_categories = [GoodsType.ResourceCategory.PASSENGER]
	check(not InventoryTransferService.validate(source, target, stack, 1).is_empty(), "Unsupported resource category is rejected")
	target.component().accepted_categories.clear()

	check(InventoryTransferService.maximum(source, target, stack) == 2, "Max accounts for free capacity")
	check(InventoryTransferService.transfer(source, target, stack, 2).is_empty(), "Valid cargo transfer succeeds")
	check(source.inventory().get_amount("coal") == 3 and target.inventory().get_amount("coal") == 2, "Cargo is conserved")
	check(notifications[0] == 1 and target.inventory().amount_used == 2, "Successful transfer updates totals and emits once")

	# transfer_maximum: whatever fits moves, a full target is no error, a refused good is.
	var more: InventoryEndpoint = endpoint("More", 2)
	var outcome: InventoryTransferOutcome = InventoryTransferService.transfer_maximum(source, more, stack)
	check(outcome.error.is_empty() and outcome.moved == 2 and not outcome.completes_trip and more.inventory().get_amount("coal") == 2,
		"transfer_maximum moves as much as fits")
	outcome = InventoryTransferService.transfer_maximum(source, more, stack)
	check(outcome.error.is_empty() and outcome.moved == 0 and source.inventory().get_amount("coal") == 1,
		"A full target moves nothing and is no error")
	var passengers_only: InventoryEndpoint = endpoint("PassengersOnly")
	passengers_only.component().accepted_categories = [GoodsType.ResourceCategory.PASSENGER]
	check(not InventoryTransferService.transfer_maximum(source, passengers_only, stack).error.is_empty(),
		"A target that never takes the good is an error")
	(target._anchor.get_ref() as Node3D).free()
	check(not target.available() and not InventoryTransferService.validate(source, target, stack, 1).is_empty(), "Freed components become unavailable")
	check(not InventoryTransferService.transfer_maximum(source, target, stack).error.is_empty(), "No access is an error")
	return true

# Destinations are physical stop IDs; moving one batch must never merge other goals.
func test_passengers() -> bool:
	var source: InventoryEndpoint = endpoint("WaitingRoom")
	var target: InventoryEndpoint = endpoint("Bus", 4)
	source.inventory().change_stack(&"passenger", 201, 3)
	source.inventory().change_stack(&"passenger", 202, 2)
	source.inventory().add(&"passenger", 1)
	var batch := InventoryStack.new(&"passenger", 3, 201)
	check(source.inventory().stacks(true).size() == 3 and source.inventory().stacks(false).is_empty(), "Passenger goals and unassigned counts form distinct rows")
	check(not InventoryTransferService.transfer(source, target, batch, 0.5).is_empty(), "Fractional passengers are rejected")
	check(InventoryTransferService.transfer(source, target, batch, 2).is_empty(), "Selected passenger batch transfers")
	check(source.inventory().stack_amount(&"passenger", 201) == 1 and target.inventory().stack_amount(&"passenger", 201) == 2, "Destination follows the transferred batch")
	check(source.inventory().stack_amount(&"passenger", 202) == 2 and source.inventory().stack_amount(&"passenger") == 1, "Other destinations and unassigned passengers stay untouched")
	check(source.inventory().storage.total_passengers + target.inventory().storage.total_passengers == 6, "Aggregate passenger totals remain conserved")
	check(not source.inventory().remove("passenger", 2), "remove() cannot take passengers bound for somewhere")

	var path := "/tmp/hinterland_inventory_transfer_roundtrip.tres"
	check(ResourceSaver.save(source.inventory(), path) == OK, "Destination groups can be saved as resource data")
	var restored: GoodsInventory = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	check(restored.stack_amount(&"passenger", 202) == 2 and restored.stack_amount(&"passenger") == 1, "Destination groups survive resource round trip")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return true

func test_separate_capacity() -> bool:
	var source: InventoryEndpoint = endpoint("MixedSource", 20)
	var target: InventoryEndpoint = endpoint("MixedTarget", 3)
	source.inventory().add(&"coal", 5)
	source.inventory().change_stack(&"passenger", 201, 5)
	var cargo := InventoryStack.new(&"coal", 5)
	var passengers := InventoryStack.new(&"passenger", 5, 201)
	check(InventoryTransferService.transfer_maximum(source, target, cargo).moved == 3,
		"Cargo fills its own allowance")
	check(target.component().free_capacity(&"coal") == 0 and target.component().free_capacity(&"passenger") == 3,
		"Full cargo storage leaves the complete passenger allowance")
	check(InventoryTransferService.maximum(source, target, passengers) == 3,
		"Passenger Max ignores cargo occupancy")
	check(InventoryTransferService.transfer_maximum(source, target, passengers).moved == 3,
		"Passengers board even when cargo is full")
	check(target.inventory().amount_used == 6 and target.inventory().used_capacity(true) == 3 and target.inventory().used_capacity(false) == 3,
		"Capacity N holds N passengers plus N cargo units")
	check(not InventoryTransferService.validate(source, target, passengers, 1).is_empty() and
		not InventoryTransferService.validate(source, target, cargo, 1).is_empty(), "Each allowance still rejects overflow")
	target.inventory().remove(&"coal", 1)
	check(InventoryTransferService.transfer(source, target, cargo, 1).is_empty(),
		"Full passenger storage does not block cargo transfers")
	# The capacity meter follows the selected passenger/cargo tab.
	var panel: InventoryTransferPanel = load("res://scenes/ui/inventory/inventory_transfer_panel.tscn").instantiate()
	host.add_child(panel)
	panel.set_endpoints([target], 0)
	check(panel._capacity.text == "3 / 3 cargo units" and panel._meter.value == 100,
		"Cargo capacity display uses the cargo allowance")
	panel.set_passengers(true)
	check(panel._capacity.text == "3 / 3 passengers" and panel._meter.value == 100,
		"Passenger capacity display uses the passenger allowance")
	panel.free()
	return true

# Exercise arrival through the same transfer controls the player uses.
func test_manual_passenger_arrival() -> bool:
	var previous_catalog: InterchangesLoader = Managers.interchanges
	var catalog := InterchangesLoader.new()
	Managers.interchanges = catalog
	var destination := InterchangeData.new()
	destination.num = 7
	destination.interchange_name = "HBF"
	destination.town_name = "Stralsund"
	destination.inventory.amount_max = 0
	catalog.by_num[7] = destination

	# The stop's physical ID differs from the destination stored in the bag.
	var stop := RoadStationData.new(21)
	stop.interchange = destination
	var view: BusStop3D = load("res://scenes/subscenes/infr/station/bus_stop_3d.tscn").instantiate()
	view.station = stop
	host.add_child(view)
	var station_access: InventoryEndpoint = InventoryEndpoint.from_node(view, "Stralsund HBF")
	station_access.entity_type = EnumEntityType.STOP
	var bag: InventoryEndpoint = endpoint("Player bag")
	bag.entity_type = EnumEntityType.PLAYER
	bag.inventory().change_stack(&"passenger", destination.num, 2)

	var dialog: InventoryTransferDialog = load("res://scenes/ui/dialogs/transfer_inventory/transfer_inventory_dialog.tscn").instantiate()
	dialog.available_endpoints.assign([bag, station_access])
	host.add_child(dialog)
	dialog._tabs._buttons[0].pressed.emit()
	var row: TreeItem = dialog._left._table.get_root().get_first_child()
	row.select(0)
	dialog._left._on_row_selected()
	dialog._maximum.pressed.emit()
	check(dialog._quantity.value == 2 and not dialog._move_right.disabled, "Max offers all arriving passengers at a full interchange")
	dialog._move_right.pressed.emit()
	check(bag.inventory().get_amount("passenger") == 0, "The player's unload button completes the trip")
	check(destination.inventory.get_amount("passenger") == 0, "Arrivals do not join waiting stock")
	check(dialog.get_node("%Status").text.contains("arrived at Stralsund HBF"), "The dialog reports arrival")

	dialog.close_all()
	await tree.process_frame
	view.free()
	Managers.interchanges = previous_catalog
	catalog.free()
	return true

func test_cargo_income() -> bool:
	var player := PlayerAvatar.new()
	var previous_player: PlayerAvatar = GlobalState.player
	GlobalState.player = player
	var company: CompanyData = player.company
	var truck: InventoryEndpoint = endpoint("Delivery truck")
	truck.entity_type = EnumEntityType.VEHICLE
	var stop: InventoryEndpoint = endpoint("Goods stop")
	stop.entity_type = EnumEntityType.STOP
	var inventory: GoodsInventory = stop.inventory()
	truck.inventory().change_stack(&"coal", -1, 2.5)
	inventory.change_stack(&"coal", -1, 0.5)
	var stack := InventoryStack.new(&"coal", 2.5)
	check(InventoryTransferService.transfer(truck, stop, stack, 2.5).is_empty(), "The truck unloads a fractional shipment")
	check(company.cash == CompanyData.STARTING_CASH, "Nobody needs it here yet: no pay")
	var consumer := IndustryType.new("TEST", "Test power plant", null, 0, RecipeItem.of_dict({"coal": 2}), RecipeItem.of_dict({}))
	var plant := Node3D.new()
	host.add_child(plant)
	var heard: Array = []
	var listener := func(amount: float, site: Node3D) -> void: heard.append([amount, site])
	SignalBus.income_earned.connect(listener)
	check(IndustryProduction.run_batch(consumer, inventory, [], 1.0, plant) == IndustryProduction.BatchResult.COMPLETED,
		"An industry consumes the first part of the shipment")
	SignalBus.income_earned.disconnect(listener)
	check(company.cargo_delivered == 2.0 and company.transport_income == 300.0,
		"An industry that uses it later pays the base price")
	check(heard.size() == 1 and is_equal_approx(heard[0][0], 300.0) and heard[0][1] == plant,
		"The payment is announced at the industry: %s" % [heard])
	plant.free()
	check(IndustryProduction.run_batch(consumer, inventory) == IndustryProduction.BatchResult.MISSING_INPUTS,
		"An incomplete delivery cannot pay out")
	var final_batch := IndustryType.new("TEST", "Test boiler", null, 0, RecipeItem.of_dict({"coal": 1}), RecipeItem.of_dict({}))
	check(IndustryProduction.run_batch(final_batch, inventory) == IndustryProduction.BatchResult.COMPLETED,
		"Delivered and existing stock can be used together")
	check(company.cargo_delivered == 2.5 and company.cash == CompanyData.STARTING_CASH + 375.0,
		"Fractional cargo pays once and pre-existing stock earns nothing")
	GlobalState.player = previous_player
	player.free()
	return true

## A vehicle bringing passengers to their destination pays out at once, announced at the vehicle
## (SignalBus.income_earned, for the income popups); a delivery worth nothing announces nothing.
func test_passenger_income_signal() -> bool:
	var player := PlayerAvatar.new()
	var previous_player: PlayerAvatar = GlobalState.player
	GlobalState.player = player
	var previous_catalog: InterchangesLoader = Managers.interchanges
	var catalog := InterchangesLoader.new()
	Managers.interchanges = catalog
	var destination := InterchangeData.new()
	destination.num = 8
	destination.inventory.amount_max = 0
	catalog.by_num[8] = destination
	var stop := RoadStationData.new(22)
	stop.interchange = destination
	var view: BusStop3D = load("res://scenes/subscenes/infr/station/bus_stop_3d.tscn").instantiate()
	view.station = stop
	host.add_child(view)
	var station_access: InventoryEndpoint = InventoryEndpoint.from_node(view, "Destination")
	station_access.entity_type = EnumEntityType.STOP
	var bus: InventoryEndpoint = endpoint("Bus")
	bus.entity_type = EnumEntityType.VEHICLE
	bus.inventory().change_stack(&"passenger", destination.num, 3)
	var heard: Array = []
	var listener := func(amount: float, site: Node3D) -> void: heard.append([amount, site])
	SignalBus.income_earned.connect(listener)
	var error: String = InventoryTransferService.transfer(bus, station_access, InventoryStack.new(&"passenger", 3, destination.num), 3)
	check(player.company.record_delivery(0.0, 0) == 0.0, "A delivery worth nothing pays nothing")
	SignalBus.income_earned.disconnect(listener)
	check(error.is_empty(), "The bus delivers its passengers: %s" % error)
	check(heard.size() == 1 and is_equal_approx(heard[0][0], 3.0 * PassengerFares.BASE_FARE) and heard[0][1] == bus.anchor(),
		"The fare is announced once, at the bus; with no known origin it is the base fare: %s" % [heard])
	view.free()
	Managers.interchanges = previous_catalog
	catalog.free()
	GlobalState.player = previous_player
	player.free()
	return true

## Cargo unloaded where it was loaded is put back, not delivered, also after a detour through the
## player's bag; only cargo from elsewhere is paid (CargoOrigins). Until 2026-12-01 loading coal at a
## stop and unloading it there again was paid as a delivery.
## Passengers pay a base fare plus a rate per km of the straight line from where they first boarded
## (economy 4a): the origin travels with them through a change of vehicles at a transfer stop, and
## the whole trip is paid once, on arrival.
func test_passenger_fares_by_distance() -> bool:
	var player := PlayerAvatar.new()
	var previous_player: PlayerAvatar = GlobalState.player
	GlobalState.player = player
	var previous_catalog: InterchangesLoader = Managers.interchanges
	var catalog := InterchangesLoader.new()
	Managers.interchanges = catalog
	# Three interchanges on a line: origin, transfer half a real km on, destination 1 real km away.
	var real_km: float = 1000.0 * GameConstants.MAP_DISTANCE_SCALE
	var stops: Array[InventoryEndpoint] = []
	for index: int in range(3):
		var interchange := InterchangeData.new()
		interchange.num = index + 1
		var access: InventoryEndpoint = endpoint("Stop %d" % (index + 1), 20)
		access.entity_type = EnumEntityType.STOP
		interchange.inventory = access.inventory()
		var stop := RoadStationData.new(30 + index)
		stop.position = Vector3(real_km * 0.5 * index, 0, 0)
		interchange.stops.append(stop)
		catalog.by_num[interchange.num] = interchange
		stops.append(access)
	var destination: int = 3
	var bus_a: InventoryEndpoint = endpoint("Bus A")
	bus_a.entity_type = EnumEntityType.VEHICLE
	var bus_b: InventoryEndpoint = endpoint("Bus B")
	bus_b.entity_type = EnumEntityType.VEHICLE
	var group := func(amount: float) -> InventoryStack: return InventoryStack.new(&"passenger", amount, destination)
	var origin_key: StringName = PassengerFares.origin_key(&"passenger", destination)

	check(is_equal_approx(PassengerFares.fare(Vector3.ZERO, Vector3(real_km, 0, 0)), 200.0), "A 1 km trip pays 200")
	stops[0].inventory().change_stack(&"passenger", destination, 3)
	InventoryTransferService.transfer(stops[0], bus_a, group.call(3), 3)
	InventoryTransferService.transfer(bus_a, stops[1], group.call(3), 3)
	check(is_equal_approx(stops[1].inventory().origins.amount_from(origin_key, stops[0].inventory().get_instance_id()), 3.0),
		"The transfer stop remembers where the passengers first boarded")
	check(player.company.transport_income == 0.0, "Changing vehicles on the way pays nothing yet")
	# One more starts at the transfer stop: half the distance.
	stops[1].inventory().change_stack(&"passenger", destination, 1)
	InventoryTransferService.transfer(stops[1], bus_b, group.call(4), 4)
	var error: String = InventoryTransferService.transfer(bus_b, stops[2], group.call(4), 4)
	check(error.is_empty(), "Bus B brings all four to their destination: %s" % error)
	var expected: float = 3.0 * (PassengerFares.BASE_FARE + PassengerFares.FARE_PER_KM) \
		+ (PassengerFares.BASE_FARE + 0.5 * PassengerFares.FARE_PER_KM)
	check(is_equal_approx(player.company.transport_income, expected) and player.company.passengers_delivered == 4,
		"Three pay for 1 km, one for 0.5 km: %.2f, expected %.2f" % [player.company.transport_income, expected])
	check(is_equal_approx(TransportAccount.of(bus_b).total.income, expected) and TransportAccount.of(bus_a).total.income == 0.0,
		"The fare is on the account of the bus that brings them there: %.2f" % TransportAccount.of(bus_b).total.income)
	check(TransportAccount.of(bus_a).total.passengers_changed == 3 and TransportAccount.of(bus_b).total.passengers_arrived == 4 and TransportAccount.of(bus_b).total.passengers_changed == 0,
		"The first bus brought 3 to change, the second 4 to where they wanted to go")
	check(bus_b.inventory().origins.amount_from(origin_key, stops[0].inventory().get_instance_id()) == 0.0,
		"The arrived passengers' origins are gone")
	Managers.interchanges = previous_catalog
	catalog.free()
	GlobalState.player = previous_player
	player.free()
	return true

func _companys_coal(stock: GoodsInventory) -> float:
	return stock.owners.amount_of(&"coal", CompanyData.current().as_owner)

func test_putting_back_is_no_delivery() -> bool:
	var player := PlayerAvatar.new()
	var previous_player: PlayerAvatar = GlobalState.player
	GlobalState.player = player
	var company: CompanyData = player.company
	var mine_stop: InventoryEndpoint = endpoint("Mine stop", 20)
	mine_stop.entity_type = EnumEntityType.STOP
	var plant_stop: InventoryEndpoint = endpoint("Plant stop", 20)
	plant_stop.entity_type = EnumEntityType.STOP
	var truck: InventoryEndpoint = endpoint("Truck")
	truck.entity_type = EnumEntityType.VEHICLE
	var bag: InventoryEndpoint = endpoint("Bag")
	bag.entity_type = EnumEntityType.PLAYER
	mine_stop.inventory().change_stack(&"coal", -1, 6)
	plant_stop.inventory().change_stack(&"coal", -1, 2)
	var coal := func(amount: float) -> InventoryStack: return InventoryStack.new(&"coal", amount)
	var mine_id: int = mine_stop.inventory().get_instance_id()
	# The mine at that stop has made 10 coal; deliveries elsewhere are credited to it (TransportCredit).
	var old_industries: IndustrySpawner = Managers.industries
	var spawner := IndustrySpawner.new()
	Managers.industries = spawner
	var mine := IndustryData.new("TEST_MINE", Vector3.ZERO, IndustryType.new("TEST_MINE", "Test mine", null, 0, [], RecipeItem.of_dict({"coal": 1})))
	mine.record_production(10.0)
	var interchange := InterchangeData.new()
	interchange.inventory = mine_stop.inventory()
	interchange.connections.connect_industry(mine)
	var mine_view := Industry3D.new()
	mine_view.industry = mine
	spawner.storage.add_container(mine_view)

	# Two days ago the mine began to wait for someone to fetch its coal.
	var old_clock: GameClock = Managers.clock
	var clock := GameClock.new()
	Managers.clock = clock
	mine.waiting.update(mine.ind_type, mine_stop.inventory(), clock.elapsed_minutes)
	clock.elapsed_minutes += 2.0 * GameClock.MINUTES_PER_DAY
	check(is_equal_approx(mine.waiting.days(&"coal", clock.elapsed_minutes), 2.0), "It has waited for two days")
	check(InventoryTransferService.transfer(mine_stop, truck, coal.call(4), 4).is_empty(), "The truck loads 4 coal at the mine stop")
	check(mine.waiting.days(&"coal", clock.elapsed_minutes) == 0.0, "Loading ends the mine's waiting")
	Managers.clock = old_clock
	clock.free()
	# 6 of 20 units in stock, 4 taken, two days of waiting: 102 % of 150 DM on average.
	check(is_equal_approx(company.spending, 612.0) and is_equal_approx(company.cash, CompanyData.STARTING_CASH - 612.0), "It pays for them: %.2f" % company.spending)
	check(is_equal_approx(mine.wealth, IndustryData.STARTING_WEALTH + 612.0), "and the mine gets the money: %.2f" % mine.wealth)
	check(is_equal_approx(TransportAccount.of(truck).total.cost, 612.0) and TransportAccount.of(mine_stop).total.cost == 0.0, "It is on the truck's account, not on the stop's")
	check(is_equal_approx(truck.inventory().origins.amount_from(&"coal", mine_id), 4.0), "The truck remembers where it loaded")
	InventoryTransferService.transfer(truck, mine_stop, coal.call(2), 2)
	check(company.transport_income == 0.0 and _companys_coal(mine_stop.inventory()) == 2.0,
		"Unloading at the same stop is no delivery; the coal stays the company's")
	InventoryTransferService.transfer(mine_stop, truck, coal.call(2), 2)
	InventoryTransferService.transfer(truck, mine_stop, coal.call(2), 2)
	check(is_equal_approx(company.spending, 612.0) and is_equal_approx(TransportAccount.of(truck).total.cost, 612.0), "so loading it again costs nothing")
	check(TransportAccount.of(truck).total.cargo == 0.0, "What is only put back wasn't carried anywhere")
	check(mine.transported_total == 0.0, "Neither loading nor putting back counts as transported")
	InventoryTransferService.transfer(truck, plant_stop, coal.call(2), 2)
	check(is_equal_approx(_companys_coal(plant_stop.inventory()), 2.0), "Unloading at another stop is a delivery")
	check(is_equal_approx(TransportAccount.of(truck).total.cargo, 2.0), "and counts as carried, sold or not")
	check(is_equal_approx(mine.transported_share(), 0.2), "2 of the mine's 10 coal were transported: %.2f" % mine.transported_share())
	check(is_equal_approx(mine.wealth, IndustryData.STARTING_WEALTH + 612.0), "and the mine isn't paid a second time")
	check(is_equal_approx(IndustryPrices.paid_for_leftover(mine_stop.inventory(), &"coal", 2.0), 120.0)
		and is_equal_approx(IndustryPrices.paid_for_leftover(plant_stop.inventory(), &"coal", 2.0), 300.0),
		"Coal put down where it is mined brings less than anyone pays for it")
	# In stock: the company's own 2 and 2 of the mine's.
	company.cash = 100.0
	var few: float = InventoryTransferService.maximum(mine_stop, truck, coal.call(4))
	check(is_equal_approx(few, 2.5), "With 100 DM it loads its own 2 and half of a third: %.3f" % few)
	check(InventoryTransferService.transfer(mine_stop, truck, coal.call(4), 4).begins_with("Insufficient funds"), "but not all 4")
	InventoryTransferService.transfer(mine_stop, truck, coal.call(few), few)
	check(is_equal_approx(company.cash, 100.0 - 75.0 * 1.13875), "That half costs 85 DM: %.4f" % company.cash)
	company.cash = 0.0
	check(InventoryTransferService.maximum(mine_stop, truck, coal.call(1)) == 0.0, "With nothing left, it buys nothing")
	InventoryTransferService.transfer(truck, mine_stop, coal.call(few), few)
	var two: Array[OwnedGoods] = [OwnedGoods.of(company.as_owner, 2.0)]
	mine_stop.inventory().owners.restore(&"coal", two)
	company.cash = CompanyData.STARTING_CASH
	spawner.storage.remove_runtime_industry(mine_view)
	mine_view.free()
	Managers.industries = old_industries
	spawner.free()

	# A detour through the player's bag doesn't hide where the coal came from.
	InventoryTransferService.transfer(mine_stop, truck, coal.call(2), 2)
	InventoryTransferService.transfer(truck, bag, coal.call(2), 2)
	InventoryTransferService.transfer(bag, truck, coal.call(2), 2)
	InventoryTransferService.transfer(truck, mine_stop, coal.call(2), 2)
	check(company.transport_income == 0.0 and _companys_coal(mine_stop.inventory()) == 2.0, "Through the bag and back is still no delivery")

	# Mixed loads: put-back coal is matched first, the rest is delivered.
	InventoryTransferService.transfer(mine_stop, truck, coal.call(2), 2)
	InventoryTransferService.transfer(plant_stop, truck, coal.call(2), 2)
	InventoryTransferService.transfer(truck, mine_stop, coal.call(3), 3)
	check(is_equal_approx(truck.inventory().origins.amount_from(&"coal", plant_stop.inventory().get_instance_id()), 1.0),
		"Of 3 coal unloaded at the mine stop, only 1 is from the plant stop; the other is still on the truck")
	check(is_equal_approx(_companys_coal(mine_stop.inventory()), 3.0), "All 3 are the company's")

	var burner := IndustryType.new("TEST", "Test burner", null, 0, RecipeItem.of_dict({"coal": 1}), RecipeItem.of_dict({}))
	var before: float = company.transport_income
	IndustryProduction.run_batch(burner, mine_stop.inventory())
	check(is_equal_approx(company.transport_income - before, 150.0), "An industry that uses 1 of them pays for it: %.0f" % (company.transport_income - before))
	GlobalState.player = previous_player
	player.free()
	return true

## Cargo is sold where an industry needs it: paid on unloading at the price of the moment, and nobody can load it again.
func test_selling() -> bool:
	var player := PlayerAvatar.new()
	var previous_player: PlayerAvatar = GlobalState.player
	GlobalState.player = player
	var company: CompanyData = player.company
	var old_industries: IndustrySpawner = Managers.industries
	var spawner := IndustrySpawner.new()
	Managers.industries = spawner
	var stop: InventoryEndpoint = endpoint("Plant stop", 20)
	stop.entity_type = EnumEntityType.STOP
	var truck: InventoryEndpoint = endpoint("Truck")
	truck.entity_type = EnumEntityType.VEHICLE
	var stock: GoodsInventory = stop.inventory()
	var type := IndustryType.new("TEST_PLANT", "Test plant", null, 0, RecipeItem.of_dict({"coal": 4}), RecipeItem.of_dict({}))
	var plant := IndustryData.new("TEST_PLANT", Vector3.ZERO, type)
	var interchange := InterchangeData.new()
	interchange.inventory = stock
	interchange.connections.connect_industry(plant)
	var view := Industry3D.new()
	view.industry = plant
	spawner.storage.add_container(view)
	truck.inventory().change_stack(&"coal", -1, 10)
	truck.inventory().change_stack(&"ore", -1, 2)
	var heard: Array = []
	var listener := func(amount: float, site: Node3D) -> void: heard.append([amount, site])
	SignalBus.income_earned.connect(listener)

	# 10 coal into the empty room for 20: from 150 % down to 115 % of 150 DM.
	var announced: float = IndustryPrices.paid_at(interchange.connections, stock, &"coal", 10)
	check(InventoryTransferService.transfer(truck, stop, InventoryStack.new(&"coal", 6), 6).is_empty(), "The truck unloads 6 coal")
	InventoryTransferService.transfer(truck, stop, InventoryStack.new(&"coal", 4), 4)
	check(is_equal_approx(company.transport_income, 1987.5) and is_equal_approx(announced, 1987.5),
		"Two loads bring as much as one, and what the window says: %.2f, %.2f" % [company.transport_income, announced])
	check(is_equal_approx(TransportAccount.of(truck).total.income, 1987.5) and TransportAccount.of(stop).total.income == 0.0, "It is on the truck's account")
	check(company.cargo_delivered == 10.0 and heard.size() == 2 and heard[0][1] == stop.anchor(), "Paid at once, at the stop")
	SignalBus.income_earned.disconnect(listener)
	InventoryTransferService.transfer(truck, stop, InventoryStack.new(&"ore", 2), 2)
	check(is_equal_approx(company.transport_income, 1987.5), "Nobody here needs ore")

	var coal := InventoryStack.new(&"coal", 10)
	check(stock.owners.amount_of(&"coal", plant.as_owner) == 10.0 and InventoryTransferService.maximum(stop, truck, coal) == 0.0, "The coal is sold")
	var bought: OwnedGoods = stock.owners.goods_of(&"coal", plant.as_owner)
	check(bought != null and bought.amount == 10.0 and is_equal_approx(bought.paid, 1987.5), "It is the plant's now, with what it paid for both loads")
	check(InventoryTransferService.transfer(stop, truck, coal, 1) == "Already sold to the industries here.", "and can't be loaded")
	check(InventoryTransferService.maximum(stop, truck, InventoryStack.new(&"ore", 2)) == 2.0, "The ore can: it is still the company's")
	stock.add(&"coal", 3)
	check(InventoryTransferService.maximum(stop, truck, coal) == 3.0, "So can coal that wasn't sold")
	InventoryTransferService.transfer(stop, truck, coal, 3)
	check(stock.owners.amount_of(&"coal", plant.as_owner) == 10.0, "Loading it leaves the sold coal alone")
	InventoryTransferService.transfer(truck, stop, coal, 3)
	check(is_equal_approx(company.transport_income, 1987.5), "Put back where it came from, it earns nothing")
	IndustryProduction.run_batch(type, stock)
	check(stock.owners.amount_of(&"coal", plant.as_owner) == 6.0 and stock.get_amount(&"coal") == 9.0, "The plant uses what it has bought first")
	check(is_equal_approx(company.transport_income, 1987.5), "and doesn't pay twice")
	bought = stock.owners.goods_of(&"coal", plant.as_owner)
	check(is_equal_approx(bought.paid, 1987.5 * 0.6), "The 6 that are left cost it 60 %% of that: %.2f" % bought.paid)

	spawner.storage.remove_runtime_industry(view)
	view.free()
	interchange.connections.clear_industries()
	GlobalState.industries.erase(plant)
	Managers.industries = old_industries
	spawner.free()
	GlobalState.player = previous_player
	player.free()
	return true

## Shops buy from their account: one short of money takes what it can pay for, and the rest stays the player's.
func test_shops_pay() -> bool:
	var player := PlayerAvatar.new()
	var previous_player: PlayerAvatar = GlobalState.player
	GlobalState.player = player
	var company: CompanyData = player.company
	var old_industries: IndustrySpawner = Managers.industries
	var spawner := IndustrySpawner.new()
	Managers.industries = spawner
	var stop: InventoryEndpoint = endpoint("Shop stop", 20)
	stop.entity_type = EnumEntityType.STOP
	var truck: InventoryEndpoint = endpoint("Bread truck", 20)
	truck.entity_type = EnumEntityType.VEHICLE
	var stock: GoodsInventory = stop.inventory()
	var interchange := InterchangeData.new()
	interchange.inventory = stock
	var shops: Array[IndustryData] = []
	var views: Array[Industry3D] = []
	for label: String in ["KONSUM", "MALL"]:
		var type := IndustryType.new(label, label, null, 0, RecipeItem.of_dict({"bread": 1}), RecipeItem.of_dict({}))
		type.shop_kind = EnumShopKind.STORE
		var shop := IndustryData.new(label, Vector3.ZERO, type)
		var view := Industry3D.new()
		view.industry = shop
		shops.append(shop)
		views.append(view)
	var konsum: IndustryData = shops[0]
	var mall: IndustryData = shops[1]
	interchange.connections.connect_industry(konsum)
	spawner.storage.add_container(views[0])
	check(konsum.wealth == 30_000.0, "A shop starts with 30,000 DM")

	# 1.9 bread for an empty shelf cost 975 DM, 2 would be more than 1,000.
	konsum.wealth = 1000.0
	truck.inventory().change_stack(&"bread", -1, 16)
	var trade: GoodsTrade = GoodsTrade.of(truck, stop, &"bread", 12)
	check(is_equal_approx(trade.sold, 1.9) and is_equal_approx(trade.unpaid, 10.1), "It can pay for 1.9 of 12: %.2f" % trade.sold)
	check(InventoryTransferService.transfer(truck, stop, InventoryStack.new(&"bread", 12), 12).is_empty(), "All 12 are unloaded")
	var paid: float = 1000.0 - konsum.wealth
	check(paid > 970.0 and paid < 980.0 and is_equal_approx(company.transport_income, paid), "What it pays is what the company gets: %.2f" % paid)
	check(is_equal_approx(stock.owners.amount_of(&"bread", konsum.as_owner), 1.9) and is_equal_approx(stock.owners.amount_of(&"bread", company.as_owner), 10.1),
		"The rest stays the company's")
	check(absf(InventoryTransferService.maximum(stop, truck, InventoryStack.new(&"bread", 12)) - 10.1) < 0.001, "and can be loaded again")

	# A shop with money comes before one without, though both need bread.
	interchange.connections.connect_industry(mall)
	spawner.storage.add_container(views[1])
	konsum.wealth = 0.0
	var before: float = company.transport_income
	InventoryTransferService.transfer(truck, stop, InventoryStack.new(&"bread", 4), 4)
	check(is_equal_approx(stock.owners.amount_of(&"bread", mall.as_owner), 4.0) and konsum.wealth == 0.0, "The mall buys the next 4")
	check(is_equal_approx(30_000.0 - mall.wealth, company.transport_income - before) and mall.wealth < 30_000.0, "and pays for them")

	for view: Industry3D in views:
		spawner.storage.remove_runtime_industry(view)
		view.free()
	interchange.connections.clear_industries()
	for shop: IndustryData in shops:
		GlobalState.industries.erase(shop)
	Managers.industries = old_industries
	spawner.free()
	GlobalState.player = previous_player
	player.free()
	return true

## 7d: what a neighbour at the station has made is paid for when it is used, by a shop and by a factory.
func test_neighbours_pay() -> bool:
	var player := PlayerAvatar.new()
	var previous_player: PlayerAvatar = GlobalState.player
	GlobalState.player = player
	var old_industries: IndustrySpawner = Managers.industries
	var spawner := IndustrySpawner.new()
	Managers.industries = spawner
	var stop: InventoryEndpoint = endpoint("Shared stop", 20)
	stop.entity_type = EnumEntityType.STOP
	var stock: GoodsInventory = stop.inventory()
	var interchange := InterchangeData.new()
	interchange.inventory = stock
	var types: Array[IndustryType] = [
		IndustryType.new("TEST_FARM", "Farm", null, 0, RecipeItem.of_dict({}), RecipeItem.of_dict({"grains": 1})),
		IndustryType.new("TEST_BAKERY", "Bakery", null, 0, RecipeItem.of_dict({"grains": 1}), RecipeItem.of_dict({"bread": 1})),
		IndustryType.new("TEST_KONSUM", "Konsum", null, 0, RecipeItem.of_dict({"bread": 1}), RecipeItem.of_dict({})),
	]
	types[2].shop_kind = EnumShopKind.STORE
	var industries: Array[IndustryData] = []
	var views: Array[Industry3D] = []
	for type: IndustryType in types:
		var industry := IndustryData.new(type.key, Vector3.ZERO, type)
		var view := Industry3D.new()
		view.industry = industry
		interchange.connections.connect_industry(industry)
		spawner.storage.add_container(view)
		industries.append(industry)
		views.append(view)
	var farm: IndustryData = industries[0]
	var bakery: IndustryData = industries[1]
	var konsum: IndustryData = industries[2]
	stock.add(&"grains", 10)
	stock.add(&"bread", 10)
	konsum.wealth = 0.0

	# 1 out of 10 in a room for 20: 86.75 % of the base price of 350 DM.
	check(IndustryProduction.run_batch(types[2], stock, [], 1.0, views[2]) == IndustryProduction.BatchResult.COMPLETED, "A shop without money sells its neighbour's bread")
	check(is_equal_approx(bakery.wealth, 1303.625), "The bakery next door gets its price: %.3f" % bakery.wealth)
	check(is_equal_approx(konsum.wealth, 303.625 * 0.2), "and the shop keeps its 20 %%: %.3f" % konsum.wealth)
	check(stock.unowned_amount(&"bread") == 9.0, "The bread that is left still belongs to the bakery")

	var before: float = bakery.wealth
	check(IndustryProduction.run_batch(types[1], stock, [], 1.0, views[1]) == IndustryProduction.BatchResult.COMPLETED, "The bakery bakes with its neighbour's grains")
	check(is_equal_approx(farm.wealth, 1130.125), "The farm gets 86.75 %% of 150 DM: %.3f" % farm.wealth)
	check(is_equal_approx(bakery.wealth, before), "A factory has no account to pay from yet")

	# Its own bread is used first, and was paid for already.
	stock.change_stack(&"bread", -1, 1, konsum.as_owner, 400.0)
	before = bakery.wealth
	var shop_before: float = konsum.wealth
	IndustryProduction.run_batch(types[2], stock, [], 1.0, views[2])
	check(is_equal_approx(bakery.wealth, before) and is_equal_approx(konsum.wealth - shop_before, 480.0), "For bread it had bought, the neighbour gets nothing")

	# Nobody here makes meat, so there is nobody to pay.
	check(IndustryPrices.paid_to_neighbours(konsum, stock, &"meat", 1.0) == 0.0 and IndustryPrices.paid_to_neighbours(bakery, stock, &"bread", 1.0) == 0.0,
		"Nobody is paid for goods without a maker, or for one's own")
	check(player.company.transport_income == 0.0, "The company has no part in it")

	# 7e: the shop's window. It sold bread for 364.35 and 480 DM that cost it 303.63 and 400.
	GlobalState.player = null
	var window := IndustryDialog.create(views[2])
	host.add_child(window)
	var money: Label = window.get_node("%ShopMoney")
	check(money.visible and money.text == "Money: 541 DM · sold for 844 DM in the last day, earned 141 DM", "The shop's window shows its money: %s" % money.text)
	konsum.wealth = 20_000.0
	stock.add(&"bread", 1)
	check(money.text.begins_with("Money: 20K DM"), "and follows it: %s" % money.text)
	window.free()
	window = IndustryDialog.create(views[1])
	host.add_child(window)
	check(not window.get_node("%ShopMoney").visible, "A factory's window doesn't")
	window.free()

	for view: Industry3D in views:
		spawner.storage.remove_runtime_industry(view)
		view.free()
	interchange.connections.clear_industries()
	for industry: IndustryData in industries:
		GlobalState.industries.erase(industry)
	Managers.industries = old_industries
	spawner.free()
	GlobalState.player = previous_player
	player.free()
	return true

## 7e: sales are forgotten after 24 hours.
func test_shop_sales() -> bool:
	var sales := ShopSales.new()
	check(sales.income(0.0) == 0.0 and sales.earned(0.0) == 0.0, "Nothing sold yet")
	sales.note(125.0, 100.0, 0.0)
	sales.note(250.0, 200.0, 600.0)
	check(sales.income(1439.0) == 375.0 and sales.earned(1439.0) == 75.0, "Two sales in one day add up")
	check(sales.income(1440.0) == 250.0 and sales.earned(1440.0) == 50.0, "A day later the first one is out")
	check(sales.income(5000.0) == 0.0, "and later both")
	return true

## A vehicle's money in the last 7 game days and in total.
func test_vehicle_account() -> bool:
	var day: float = GameClock.MINUTES_PER_DAY
	var account := TransportAccount.new()
	check(account.week(0.0).profit() == 0.0 and account.total.profit() == 0.0, "A new vehicle has earned nothing")
	account.spend(100.0, 0.0)
	account.earn(300.0, 30.0)
	account.carried_passengers(4, true, 40.0)
	account.carried_passengers(6, false, 40.0)
	account.carried_cargo(2.5, 40.0)
	account.earn(50.0, 3.0 * day)
	account.earn(0.0, 5.0 * day)
	var week: TransportSums = account.week(3.0 * day)
	check(week.income == 350.0 and week.cost == 100.0 and week.profit() == 250.0, "All of it is in the last 7 days")
	check(week.passengers() == 10 and week.passengers_changed == 6 and week.cargo == 2.5, "and so is what it carried")
	check(account._hours.size() == 2, "What was booked in the same hour is kept as one: %d" % account._hours.size())
	check(account.week(7.0 * day - 1.0).profit() == 250.0, "still just before the 7 days are over")
	week = account.week(7.0 * day)
	check(week.profit() == 50.0 and week.passengers() == 0, "A week later the first day is out: %.0f" % week.profit())
	check(account.week(20.0 * day).profit() == 0.0 and account.total.profit() == 250.0 and account.total.passengers() == 10, "Later all of it, but the total stays")
	for hour: int in range(24 * 20):
		account.earn(1.0, hour * 60.0)
	check(account._hours.size() == 168 and account.week(20.0 * day - 1.0).income == 168.0, "No more than a week is kept: %d" % account._hours.size())
	account.spend(1000.0, 20.0 * day)
	check(account.week(20.0 * day).profit() < 0.0, "Cargo bought and not sold yet is a loss")

	check(TransportAccount.of(null) == null, "Without an endpoint there is no account")
	var crate := Node3D.new()
	crate.add_child(InventoryContainer.new())
	host.add_child(crate)
	check(TransportAccount.of(InventoryEndpoint.from_node(crate)) == null, "What is no vehicle has none")
	crate.free()
	var car := RoadVehicle3D.new()
	var train := Train3D.new()
	check(car.account != null and train.account != null and car.account != train.account, "Cars and trains have one each")
	car.free()
	train.free()
	return true

## Two owners in one storage: each has an amount of its own, and what it paid for it.
func test_owners() -> bool:
	var stock := GoodsInventory.new()
	stock.amount_max = 60.0
	var owners: GoodsOwners = stock.owners
	var konsum: OwnerData = OwnerData.of(EnumOwnerKind.INDUSTRY, "Konsum", 0.0)
	var mall: OwnerData = OwnerData.of(EnumOwnerKind.INDUSTRY, "Mall", 0.0)
	var company: OwnerData = OwnerData.of(EnumOwnerKind.PLAYER, "Company", 0.0)
	stock.change_stack(&"bread", -1, 4, konsum, 1000.0)
	stock.change_stack(&"bread", -1, 2, konsum, 800.0)
	stock.change_stack(&"bread", -1, 6, mall, 2400.0)
	stock.change_stack(&"bread", -1, 5, company)
	stock.add(&"bread", 3)
	check(owners.amount_of(&"bread", konsum) == 6.0 and owners.goods_of(&"bread", konsum).paid == 1800.0, "Two purchases of one owner add up")
	check(owners.total(&"bread") == 17.0 and stock.unowned_amount(&"bread") == 3.0 and owners.goods_of(&"milk", mall) == null,
		"Of the 20, 3 are the bakery's; there is no milk")

	# Using 15: its own 6, the mall's 6, then 3 of the company's; the bakery's stay.
	var used: Array[String] = []
	for part: OwnedGoods in owners.parts_for_use(&"bread", 15.0, konsum, company):
		used.append("%s %.0f" % [part.owner.owner_name, part.amount])
	check(", ".join(used) == "Konsum 6, Mall 6, Company 3", "Whose bread is used first: %s" % [used])
	var parts: Array[OwnedGoods] = owners.parts_for_use(&"bread", 18.0, konsum, company)
	check(parts.size() == 4 and parts[3].owner == null and parts[3].amount == 1.0, "The bakery's comes last")
	check(is_equal_approx(parts[0].paid, 1800.0) and is_equal_approx(parts[1].paid, 2400.0) and parts[3].paid == 0.0, "Each part comes with what it cost")

	# A shop leaves the mall's 6 alone: 6 + 5 + 3 are there for the Konsum.
	check(stock.amount_for(&"bread", konsum) == 14.0 and stock.amount_for(&"bread", mall) == 14.0, "Each has 6 of its own and the 8 that no industry bought")
	var own_only: Array[String] = []
	for part: OwnedGoods in owners.parts_for_use(&"bread", 12.0, konsum, company, true):
		own_only.append("%s %.0f" % [part.owner.owner_name if part.owner != null else "Bakery", part.amount])
	check(", ".join(own_only) == "Konsum 6, Company 5, Bakery 1", "The Konsum doesn't sell the mall's: %s" % [own_only])

	check(stock.change_stack(&"bread", -1, -2, konsum) and is_equal_approx(owners.goods_of(&"bread", konsum).paid, 1200.0), "Taking a third of theirs takes a third of the cost")
	check(not stock.change_stack(&"bread", -1, -5, konsum), "They have only 4 left")
	# 18 are left: 3 of nobody, 4 + 6 + 5 owned. Taking 6 leaves 80 % to everyone.
	stock.remove(&"bread", 6)
	check(is_equal_approx(owners.amount_of(&"bread", konsum), 3.2) and is_equal_approx(owners.amount_of(&"bread", mall), 4.8)
		and is_equal_approx(owners.amount_of(&"bread", company), 4.0), "Without an owner, first what is nobody's goes, then the same share of everyone's")

	# The second change can't happen, so the first is undone.
	var transaction := GoodsTransaction.new()
	transaction.change(stock, &"bread", -1, -3.0, konsum).change(stock, &"ore", -1, -1.0)
	check(not transaction.transact() and is_equal_approx(owners.amount_of(&"bread", konsum), 3.2)
		and is_equal_approx(owners.goods_of(&"bread", konsum).paid, 960.0) and is_equal_approx(stock.get_amount("bread"), 12.0), "An undone change gives everyone theirs back")

	var other := GoodsOwners.new()
	other.add(&"bread", 1.0, mall, 100.0)
	owners.merge(other)
	check(is_equal_approx(owners.amount_of(&"bread", mall), 5.8) and other.amount_of(&"bread", mall) == 1.0, "Joined storages add up by owner")
	return true

## Capacity is GoodsInventory.amount_max alone; what is used is read from the storage, never kept
## twice (inventory cleanup step 2). Until 2026-12-01 two copies were kept in step by hand.
func test_capacity_in_one_place() -> bool:
	var bin: InventoryEndpoint = endpoint("Coal bin", 12)
	var inventory: GoodsInventory = bin.inventory()
	check(inventory.amount_max == 12.0 and inventory.storage.get("max_storage") == null, "The capacity lives on the inventory only")
	inventory.add(&"coal", 4)
	check(inventory.amount_used == 4.0 and inventory.amount_used == inventory.storage.current_storage, "What is used is read from the storage")
	check(is_equal_approx(bin.component().free_capacity(), 8.0), "Free capacity follows: %.1f" % bin.component().free_capacity())
	inventory.remove(&"coal", 1)
	check(inventory.amount_used == 3.0, "and changes with the stock, without a refresh")
	return true

## Every inventory owner answers get_entity_data() with its game entity, whose type says what it is:
## the player too (inventory cleanup 5a), and road vehicles, which aren't GameEntity3D views.
func test_owner_entity_types() -> bool:
	var player := PlayerAvatar.new()
	check(player.get_entity_data() != null and player.get_entity_data().type == EnumEntityType.PLAYER, "The player is a PLAYER entity")
	player.free()
	var car: RoadVehicle3D = RoadVehicle3D.of("trabant_601_green")
	check(car != null and car.get_entity_data() == car.vehicle_obj and car.get_entity_data().type == EnumEntityType.VEHICLE,
		"A road vehicle answers with its VehicleData")
	if car != null:
		car.free()
	var view := GameEntity3D.new()
	view.entity = GameEntityData.new(EnumEntityType.INDUSTRY)
	check(view.get_entity_data() == view.entity and view.get_entity_data().type == EnumEntityType.INDUSTRY, "A view answers with the entity it shows")
	view.free()
	return true

## What owners may do with goods is decided by their entity type alone (InventoryRoles), and an
## endpoint reads that type from its owner (inventory cleanup 5b).
func test_inventory_roles() -> bool:
	check(InventoryRoles.is_carrier(EnumEntityType.VEHICLE) and InventoryRoles.is_carrier(EnumEntityType.TRAIN)
		and InventoryRoles.is_carrier(EnumEntityType.PLAYER), "Vehicles, trains and the player carry goods")
	check(not InventoryRoles.is_carrier(EnumEntityType.STOP) and not InventoryRoles.is_carrier(&""), "Stops and unknown owners don't")
	check(InventoryRoles.counts_as_delivery(EnumEntityType.VEHICLE, EnumEntityType.STOP)
		and InventoryRoles.counts_as_delivery(EnumEntityType.TRAIN, EnumEntityType.INDUSTRY), "A vehicle or train unloading at a stop or industry delivers")
	check(not InventoryRoles.counts_as_delivery(EnumEntityType.PLAYER, EnumEntityType.STOP), "Goods carried by hand are no delivery")
	check(not InventoryRoles.counts_as_delivery(EnumEntityType.VEHICLE, EnumEntityType.VEHICLE), "Vehicle to vehicle is no delivery")
	check(InventoryRoles.is_stop(EnumEntityType.STOP) and not InventoryRoles.is_stop(EnumEntityType.INDUSTRY), "Only stops are stops, not industries")

	var plant := GameEntity3D.new()
	plant.entity = GameEntityData.new(EnumEntityType.INDUSTRY)
	plant.add_child(InventoryContainer.new())
	host.add_child(plant)
	check(InventoryEndpoint.from_node(plant).entity_type == EnumEntityType.INDUSTRY, "An endpoint reads its owner's entity type")
	plant.free()
	check(endpoint("Plain node").entity_type == &"", "A plain node is no entity: the type stays empty")
	return true

## The container applies its capacity when it changes, never when read, and the entity alone decides
## which stock it gives access to (inventory cleanup step 3).
func test_container_capacity_and_sharing() -> bool:
	var holder := Node3D.new()
	var component := InventoryContainer.new()
	component.capacity_override = 30
	holder.add_child(component)
	host.add_child(holder)
	check(component.get_inventory().amount_max == 30.0, "A capacity set before the stock exists is applied when it is made")
	component.capacity_override = 12
	check(component.inventory.amount_max == 12.0, "Changing the capacity applies it at once, without reading the stock")
	component.inventory.amount_max = 50
	check(component.get_inventory().amount_max == 50.0, "Reading the stock no longer resets its capacity")
	holder.free()

	var stop := SharingStop.new()
	var own := InventoryContainer.new()
	stop.add_child(own)
	host.add_child(stop)
	check(stop.get_inventory() == own.inventory and own.get_inventory() == own.inventory, "Without sharing, entity and component give the own stock")
	stop.shared = GoodsInventory.new()
	check(stop.get_inventory() == stop.shared and own.get_inventory() == stop.shared, "With sharing, both give the shared stock")
	check(own.own_inventory() != stop.shared, "The own stock stays apart for when the sharing ends")
	stop.free()
	return true


## GoodsInventory keeps the stock; PassengerGroups and GoodsOwners keep where passengers go and
## whose the cargo is, and change_stack() keeps all three in step (inventory cleanup step 3).
func test_inventory_parts() -> bool:
	var stock := GoodsInventory.new()
	check(stock.passengers is PassengerGroups and stock.owners is GoodsOwners, "Every inventory has both helpers")
	stock.change_stack(&"passenger", 7, 3)
	stock.add(&"passenger", 2)
	check(stock.passengers.amount(&"passenger", 7) == 3.0 and stock.passengers.assigned_total(&"passenger") == 3.0
		and stock.stack_amount(&"passenger") == 2.0, "Passenger groups count the ones going somewhere; the rest are unassigned")
	stock.change_stack(&"passenger", 7, -3)
	check(stock.passengers.destinations(&"passenger").is_empty(), "An emptied group goes")
	stock.add(&"coal", 5)
	var someone: OwnerData = OwnerData.of(EnumOwnerKind.PLAYER, "Someone", 0.0)
	stock.owners.add(&"coal", 3, someone)
	stock.remove(&"coal", 2)
	check(stock.owners.amount_of(&"coal", someone) == 3.0 and stock.unowned_amount(&"coal") == 0.0, "What nobody owns is removed first")
	check(not stock.change_stack(&"coal", -1, -1.0, OwnerData.new()) and stock.get_amount("coal") == 3.0, "Nobody can take what isn't theirs")
	check(stock.change_stack(&"coal", -1, -2.0, someone) and stock.owners.amount_of(&"coal", someone) == 1.0, "Their own they can")

	var other := GoodsInventory.new()
	other.change_stack(&"passenger", 9, 4)
	other.add(&"coal", 1)
	other.owners.add(&"coal", 1, someone)
	stock.absorb_stock(other)
	check(stock.stack_amount(&"passenger", 9) == 4.0 and stock.owners.amount_of(&"coal", someone) == 2.0,
		"Joining stock merges passenger groups and owners")
	return true


## The machinery under GoodsTransaction: changes made while held are announced once, at the last
## release, and only if something changed and the caller wants it announced (inventory signals step 1).
func test_held_changes() -> bool:
	var stock := GoodsInventory.new()
	var heard: Array[int] = [0]
	stock.goods_change.connect(func() -> void: heard[0] += 1)
	stock.add(&"coal", 1)
	check(heard[0] == 1, "A change on its own is announced at once")
	stock.hold_changes()
	stock.add(&"coal", 1)
	stock.hold_changes()
	stock.add(&"coal", 1)
	stock.release_changes()
	check(heard[0] == 1, "Nested holds wait for the last release")
	stock.release_changes()
	check(heard[0] == 2 and stock.get_amount("coal") == 3.0, "The last release announces both changes once")
	stock.hold_changes()
	stock.release_changes()
	check(heard[0] == 2, "Nothing changed, nothing announced")
	stock.hold_changes()
	stock.add(&"coal", 1)
	stock.remove(&"coal", 1)
	stock.release_changes(false)
	check(heard[0] == 2, "A rolled-back run isn't announced")
	stock.release_changes()
	stock.add(&"coal", 1)
	check(heard[0] == 3, "An extra release does no harm; later changes are announced again")
	return true


## A GoodsTransaction changes several inventories together or not at all: on success each announces
## once, after `after` ran; on failure everything (delivered marks included) is put back, nothing is
## announced, and failed_at names the refusing change.
func test_goods_transaction() -> bool:
	var truck := GoodsInventory.new()
	var stop := GoodsInventory.new()
	truck.add(&"coal", 4)
	var someone: OwnerData = OwnerData.of(EnumOwnerKind.PLAYER, "Someone", 0.0)
	truck.owners.add(&"coal", 3, someone)
	var heard: Array[int] = [0, 0]
	truck.goods_change.connect(func() -> void: heard[0] += 1)
	stop.goods_change.connect(func() -> void: heard[1] += 1)
	var seen_in_after: Array = []

	var move := GoodsTransaction.new()
	move.change(truck, &"coal", -1, -2.0).change(stop, &"coal", -1, 2.0)
	var after := func() -> void: seen_in_after.append([stop.get_amount("coal"), heard[1]])
	check(move.transact(after) and move.failed_at == -1, "Both sides move together")
	check(truck.get_amount("coal") == 2.0 and stop.get_amount("coal") == 2.0, "The stock moved")
	check(heard == [1, 1], "Each side announces once: %s" % [heard])
	check(seen_in_after == [[2.0, 0]], "`after` sees the finished move before anything is announced")
	check(not move.transact(), "A transaction runs once")

	var too_much := GoodsTransaction.new()
	too_much.change(stop, &"coal", -1, 1.0).change(truck, &"coal", -1, -5.0)
	var ran_after: Array[bool] = [false]
	check(not too_much.transact(func() -> void: ran_after[0] = true) and too_much.failed_at == 1, "Taking more than there is fails at change 1")
	check(stop.get_amount("coal") == 2.0 and truck.get_amount("coal") == 2.0, "The change already made is undone")
	check(heard == [1, 1] and not ran_after[0], "A failed transaction announces nothing and skips `after`")

	var marked := GoodsTransaction.new()
	var before: float = truck.owners.amount_of(&"coal", someone)
	marked.change(truck, &"coal", -1, -1.0).change(truck, &"passenger", 5, 0.5)
	check(not marked.transact() and truck.owners.amount_of(&"coal", someone) == before,
		"Undoing a removal gives the owner back what it took: %.1f" % truck.owners.amount_of(&"coal", someone))
	return true


## Every inventory component is in the INVENTORY_ACCESS group while in the tree; an owner names itself
## and says where it is reached (inventory signals step 2).
func test_access_group() -> bool:
	var bin: InventoryEndpoint = endpoint("Bin")
	check(bin.component().is_in_group(InventoryContainer.GROUP) and InventoryContainer.GROUP == &"INVENTORY_ACCESS",
		"A component in the tree is an access point")
	var owner := DescribedOwner.new()
	var hatch := Node3D.new()
	owner.hatch = hatch
	owner.add_child(hatch)
	owner.add_child(InventoryContainer.new())
	host.add_child(owner)
	var found: InventoryEndpoint = InventoryEndpoint.from_node(owner)
	check(found.label == "Barge 1" and found.anchor() == hatch, "The owner names itself and says where it is reached")
	check(InventoryEndpoint.from_node(owner, "Named here").label == "Named here", "A given title wins")
	var component: InventoryContainer = InventoryContainer.find_on(owner)
	check(tree.get_nodes_in_group(InventoryContainer.GROUP).has(component), "In the tree, it is listed")
	owner.remove_child(component)
	# Godot keeps the membership on the node; the tree just doesn't list it any more.
	check(not tree.get_nodes_in_group(InventoryContainer.GROUP).has(component), "Out of the tree, no longer listed")
	component.free()
	owner.free()
	return true

## Each changed row is announced with its net change, at once or at the end of a transaction, and a
## rolled-back move announces nothing (inventory signals step 3).
func test_stock_changed() -> bool:
	var stock := GoodsInventory.new()
	var rows: Array = []
	stock.stock_changed.connect(func(key: StringName, destination: int, delta: float) -> void: rows.append([key, destination, delta]))
	stock.add(&"coal", 2)
	check(rows == [[&"coal", -1, 2.0]], "A change on its own is announced at once: %s" % [rows])
	rows.clear()
	var transaction := GoodsTransaction.new()
	transaction.change(stock, &"coal", -1, 3.0).change(stock, &"coal", -1, -1.0).change(stock, &"passenger", 4, 2.0)
	transaction.transact()
	check(rows == [[&"coal", -1, 2.0], [&"passenger", 4, 2.0]], "A transaction announces each row once, with its net change: %s" % [rows])
	rows.clear()
	var failing := GoodsTransaction.new()
	failing.change(stock, &"coal", -1, 1.0).change(stock, &"coal", -1, -50.0)
	failing.transact()
	check(rows.is_empty(), "A rolled-back transaction announces no rows")
	var other := GoodsInventory.new()
	other.change_stack(&"passenger", 9, 3)
	other.add(&"passenger", 1)
	stock.absorb_stock(other)
	check(rows.has([&"passenger", 9, 3.0]) and rows.has([&"passenger", -1, 1.0]), "Joining announces every row brought in: %s" % [rows])
	return true


## An owner that names itself and is reached at a hatch, like a future barge.
class DescribedOwner extends Node3D:
	var hatch: Node3D

	func inventory_label() -> String:
		return "Barge 1"

	func inventory_access_point() -> Node3D:
		return hatch


## An entity that shares another stock when told to, like a stop of an interchange.
class SharingStop extends InventoryEntity3D:
	var shared: GoodsInventory

	func get_shared_inventory() -> GoodsInventory:
		return shared


# Exercise the actual GAZ picker, both transfer buttons, filters, tabs and modal cleanup.
func test_vehicle_dialog() -> bool:
	var previous_player: PlayerAvatar = GlobalState.player
	var previous_camera: Camera3D = GlobalState.active_cam
	var previous_blocked: bool = UiState.movement_blocked
	var previous_mouse: Input.MouseMode = Input.mouse_mode
	var player: PlayerAvatar = load("res://scenes/subscenes/player.tscn").instantiate()
	host.add_child(player)
	var walking: BasicFpsPlayer = player.walking_body
	var previous_process: int = walking.process_mode
	var truck := RoadVehicle3D.of("ifa_w50_covered")
	truck.freeze = true
	host.add_child(truck)
	truck.owned_by = player.company.as_owner
	check(player.control.enter_road_vehicle(truck), "Fixture boards the IFA")
	var driving_mouse := Input.mouse_mode
	var items: Array[InventoryEndpoint] = InventorySelectionService.new().discover()
	check(not items.is_empty() and items[0].inventory() == truck.get_inventory(), "Occupied IFA is discovered before the player bag")
	check(items.size() > 1 and items[1].inventory() == player.get_inventory() and player.get_inventory().amount_max == 3.0, "The avatar root exposes the existing three-unit bag")
	check(truck.get_inventory().amount_max == 12 and not truck.inventory_component.accepts(&"passenger"), "IFA uses its freight-only catalog capacity")
	check(_test_nearby_stops() == true, "Nearby stop discovery completes")
	var stop: InventoryEndpoint = endpoint("DepotStock", 100)
	stop.entity_type = EnumEntityType.STOP
	stop.inventory().add("lumber", 16)
	stop.inventory().change_stack(&"passenger", 201, 3)
	items.append(stop)

	var dialog: InventoryTransferDialog = load("res://scenes/ui/dialogs/transfer_inventory/transfer_inventory_dialog.tscn").instantiate()
	dialog.available_endpoints = items
	host.add_child(dialog)
	await tree.process_frame
	await tree.process_frame
	check(dialog._left.endpoint.inventory() == truck.get_inventory() and dialog._right.endpoint == stop, "Dialog defaults to occupied truck and a stop")
	check(dialog._tabs.current_tab == 1 and dialog._right._table.columns == 2, "Freight vehicle starts on Cargo")
	check(dialog._quantity.value == 1, "Cargo quantity defaults to exactly one unit")
	check(walking.process_mode == Node.PROCESS_MODE_DISABLED and UiState.movement_blocked, "Inventory dialog suspends walking")

	var row: TreeItem = dialog._right._table.get_root().get_first_child()
	check(row != null and row.get_icon(0) != null, "Cargo rows display existing resource icons")
	row.select(0)
	dialog._right._on_row_selected()
	dialog._maximum.pressed.emit()
	check(dialog._quantity.value == 12 and not dialog._move_left.disabled, "Max selects the truck's remaining capacity")
	dialog._move_left.pressed.emit()
	await tree.process_frame
	await tree.process_frame
	check(truck.get_inventory().get_amount("lumber") == 12 and stop.inventory().get_amount("lumber") == 4, "Move-left button loads the IFA")
	row = dialog._left._table.get_root().get_first_child()
	row.select(0)
	dialog._left._on_row_selected()
	dialog._quantity.value = 1
	dialog._move_right.pressed.emit()
	await tree.process_frame
	check(truck.get_inventory().get_amount("lumber") == 11 and stop.inventory().get_amount("lumber") == 5, "Move-right button unloads the IFA")

	dialog._right._search.text = "missing"
	dialog._right._refresh()
	check(dialog._right._table.get_root().get_first_child() == null, "Search filters nonmatching resources")
	dialog._right._search.text = ""
	dialog._tabs._buttons[0].pressed.emit()
	check(dialog._right._table.columns == 3 and dialog._quantity.step == 1, "Passenger tab shows destination column and whole quantities")
	row = dialog._right._table.get_root().get_first_child()
	check(row.get_metadata(0).destination_interchange == 201, "Passenger row retains its interchange destination")

	dialog.close_all()
	await tree.process_frame
	check(UiState.current_diag == null and walking.process_mode == Node.PROCESS_MODE_DISABLED, "Closing clears the dialog and keeps walking suspended while driving")
	check(UiState.movement_blocked == previous_blocked and Input.mouse_mode == driving_mouse, "Closing restores the driving input state")
	player.control.exit_vehicle()
	check(walking.process_mode == previous_process, "Exiting the vehicle restores walking")
	Input.mouse_mode = previous_mouse
	player.free()
	truck.free()
	GlobalState.player = previous_player
	GlobalState.active_cam = previous_camera
	return true

# Nearby road stops have separate identities even when they share a name.
func _test_nearby_stops() -> bool:
	var previous_stops: RoadStopsLoader = Managers.road_stops
	var previous_interchanges: InterchangesLoader = Managers.interchanges
	var stops := RoadStopsLoader.new()
	var interchanges := InterchangesLoader.new()
	host.add_child(stops)
	host.add_child(interchanges)
	Managers.road_stops = stops
	Managers.interchanges = interchanges
	var records: Array[RoadStationData] = []
	for id: int in [201, 202, 203]:
		var record := RoadStationData.new(id, "Market")
		record.position.x = 5 if id != 203 else 30
		record.hide_building = true
		var view: BusStop3D = load("res://scenes/subscenes/infr/station/bus_stop_3d.tscn").instantiate()
		view.station = record
		stops.add_child(view)
		stops.containers_by_num[id] = view
		interchanges.stops_by_num[id] = record
		records.append(record)
	var found: Array[InventoryEndpoint] = InventorySelectionService.new().discover()
	var stop_count: int = 0
	for item: InventoryEndpoint in found:
		# Nobody tells discovery what a stop is: its own entity data (RoadStationData) says STOP.
		if item.entity_type == EnumEntityType.STOP:
			stop_count += 1
	check(stop_count == 2, "Discovery includes both nearby physical road stops and excludes distant stops")
	check(InventoryPresentationHelper.destination(201) != InventoryPresentationHelper.destination(202), "Unknown interchange IDs retain distinct fallback labels")
	stops.free()
	interchanges.free()
	Managers.road_stops = previous_stops
	Managers.interchanges = previous_interchanges
	return true
