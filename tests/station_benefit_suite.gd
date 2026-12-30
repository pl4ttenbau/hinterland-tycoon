## What buildings do for a station: longer patience and more room (StationBenefit, InterchangeData), and how a station
## shares that room among the goods needed there.
## godot --headless --path . --script res://tests/station_benefit_test.gd -- --no-mcp
extends Node

const FixedPrices = preload("res://tests/fixed_prices.gd")

const TARGET: int = 7

var failures: int = 0
var checks: int = 0

func _ready() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	get_tree().create_timer(30.0).timeout.connect(func() -> void: get_tree().quit(1))
	check(GameTypes.ensure_initialized() == OK, "Goods are known")
	FixedPrices.apply()
	# New industries register with the spawner's store (IndustryData._autoregister()).
	var old_spawner: IndustrySpawner = Managers.industries
	var old_industries: Array[IndustryData] = GlobalState.industries.duplicate()
	var spawner := IndustrySpawner.new()
	Managers.industries = spawner
	for method: String in ["test_adding_up", "test_reach", "test_joining", "test_road_stop_types", "test_room", "test_production_uses_the_room", "test_patience",
			"test_sharing_default", "test_shares", "test_sharing_a_full_station", "test_fishery_keeps_going", "test_stock_view"]:
		check(call(method) == true, method + " completes without a runtime error")
	Managers.industries = old_spawner
	GlobalState.industries.assign(old_industries)
	spawner.free()
	print("Station benefit tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

func _station() -> InterchangeData:
	var station := InterchangeData.new()
	station.num = 1
	return station

func test_adding_up() -> bool:
	var station: InterchangeData = _station()
	var normal: float = GameConstants.PASSENGER_PATIENCE_SECONDS
	check(station.patience_seconds() == normal and station.inventory.capacity(true) == 60.0 and station.inventory.capacity(false) == 60.0,
		"Without buildings a station has the normal patience and room")
	var hall: StationBenefit = StationBenefit.of(300.0, 40.0, 0.0)
	var shed: StationBenefit = StationBenefit.of(0.0, 0.0, 100.0)
	station.add_benefit(hall)
	station.add_benefit(StationBenefit.of(60.0, 10.0, 0.0))
	station.add_benefit(shed)
	check(station.patience_seconds() == normal + 360.0, "Patience adds up: %f" % station.patience_seconds())
	check(station.inventory.capacity(true) == 110.0 and station.inventory.capacity(false) == 160.0,
		"Room adds up, for passengers and cargo apart: %f, %f" % [station.inventory.capacity(true), station.inventory.capacity(false)])
	check(_station().patience_seconds() == normal and _station().inventory.capacity(true) == 60.0, "Other stations are as before")
	station.remove_benefit(hall)
	check(station.patience_seconds() == normal + 60.0 and station.inventory.capacity(true) == 70.0 and station.inventory.capacity(false) == 160.0,
		"A building that goes takes only its own share along")
	return true

## Of the reach only the best building counts, and only platforms gain by it. Homes and industries apart.
func test_reach() -> bool:
	var station: InterchangeData = _station()
	var platform := RailStationData.new(1)
	var bus_stop := RoadStationData.new(2)
	platform.interchange = station
	bus_stop.interchange = station
	for cargo: bool in [false, true]:
		check(StationReach.of_stop(platform, cargo) == 90.0 and StationReach.of_stop(bus_stop, cargo) == 60.0, "Without buildings: 90 m and 60 m")
	var house: StationBenefit = StationBenefit.of(0.0, 0.0, 0.0, 10.0)
	station.add_benefit(StationBenefit.of(0.0, 0.0, 0.0, 5.0))
	station.add_benefit(StationBenefit.of(0.0, 0.0, 0.0, 5.0))
	check(StationReach.of_stop(platform, false) == 95.0, "Two huts reach no further than one: %f" % StationReach.of_stop(platform, false))
	station.add_benefit(house)
	check(StationReach.of_stop(platform, false) == 100.0 and StationReach.of_stop(bus_stop, false) == 60.0, "The station house counts instead, and not for the bus stop")
	check(StationReach.of_stop(platform, true) == 90.0, "None of them reaches further for industries")
	station.remove_benefit(house)
	check(StationReach.of_stop(platform, false) == 95.0, "Without it the huts count again")
	station.add_benefit(StationBenefit.of(0.0, 0.0, 0.0, 0.0, 10.0))
	check(StationReach.of_stop(platform, true) == 100.0 and StationReach.of_stop(platform, false) == 95.0 and StationReach.of_stop(bus_stop, true) == 60.0, "A goods shed is for industries only")
	check(StationReach.of_stop(RailStationData.new(3), false) == 90.0, "A platform without a station reaches 90 m")
	return true

## New stops join from further away with a building; again only the best one counts.
func test_joining() -> bool:
	var station: InterchangeData = _station()
	check(StationReach.to_join(station) == 25.0, "Without buildings: 25 m")
	var hut: StationBenefit = StationFacilityCatalog.find("wellblechbude").benefit
	var house: StationBenefit = StationFacilityCatalog.find("altefaehr_station_house").benefit
	station.add_benefit(hut)
	station.add_benefit(hut)
	check(StationReach.to_join(station) == 40.0, "Two waiting huts: 40 m, like one: %f" % StationReach.to_join(station))
	station.add_benefit(house)
	check(StationReach.to_join(station) == 50.0, "A station house: 50 m: %f" % StationReach.to_join(station))
	var goods: InterchangeData = _station()
	goods.add_benefit(StationFacilityCatalog.find("gartz_goods_shed").benefit)
	check(StationReach.to_join(goods) == 25.0, "A goods shed changes nothing")
	return true

## The kinds of road stops differ in price and reach; everything older is a shelter.
func test_road_stop_types() -> bool:
	var keys: Array = RoadStopTypeCatalog.all().map(func(type: RoadStopType) -> String: return type.key)
	check(keys == ["H_SIGN", "SHELTER", "CARGO_DROP_OFF"], "Three kinds, in the order of the file: %s" % [keys])
	var expected: Dictionary = {"H_SIGN": [2_000, 40.0, 40.0], "SHELTER": [5_000, 60.0, 60.0], "CARGO_DROP_OFF": [8_000, 40.0, 80.0],
		"": [5_000, 60.0, 60.0], "STATION_GOODS": [5_000, 60.0, 60.0]}
	for key: String in expected:
		var stop := RoadStationData.new(2)
		stop.station_type = key
		var found: Array = [StopBuilder.cost(EnumInfrDomain.ROAD, key), StationReach.of_stop(stop, false), StationReach.of_stop(stop, true)]
		check(found == expected[key], "Price and reach of \"%s\": %s" % [key, found])
	check(StopBuilder.cost(EnumInfrDomain.RAIL, "STATION_GOODS") == CompanyData.STOP_COST, "Platforms keep their price")
	var good: Dictionary = {"key": "A", "display_name": "A", "cost": 1, "passenger_reach": 2, "cargo_reach": 3}
	var problems: Array[String] = []
	var types: Dictionary[String, RoadStopType] = RoadStopTypeCatalog.read_types([good, good, {"key": "B"}, 5], problems)
	check(types.keys() == ["A"] and problems.size() == 3, "Duplicate and broken entries are left out and reported: %s" % [problems])
	return true

func test_room() -> bool:
	var station: InterchangeData = _station()
	var access := InventoryContainer.new()
	access.inventory = station.inventory
	station.inventory.change_stack(&"passenger", TARGET, 60)
	station.inventory.change_stack(&"coal", -1, 60)
	check(access.free_capacity(&"passenger") == 0.0 and access.free_capacity(&"coal") == 0.0, "The station is full")
	var hall: StationBenefit = StationBenefit.of(0.0, 40.0, 0.0)
	station.add_benefit(hall)
	check(access.free_capacity(&"passenger") == 40.0 and access.free_capacity(&"coal") == 0.0, "A waiting room makes room for people, not for coal")
	station.inventory.change_stack(&"passenger", TARGET, 30)
	station.remove_benefit(hall)
	check(station.inventory.used_capacity(true) == 90.0 and access.free_capacity(&"passenger") == 0.0, "Without it nobody is thrown out, but nobody new fits in")
	access.free()
	return true

## Industries linked to a station produce into its shared stock.
func test_production_uses_the_room() -> bool:
	var station: InterchangeData = _station()
	station.inventory.change_stack(&"coal", -1, 55)
	var recipe := IndustryType.new("TEST_MINE", "Test mine", null, 20)
	recipe.produces.append(RecipeItem.new("coal", 10.0))
	check(IndustryProduction.run_batch(recipe, station.inventory) == IndustryProduction.BatchResult.STORAGE_FULL, "65 of 60 do not fit")
	station.add_benefit(StationBenefit.of(0.0, 0.0, 20.0))
	check(IndustryProduction.run_batch(recipe, station.inventory) == IndustryProduction.BatchResult.COMPLETED, "In a goods shed they do")
	return true

func test_patience() -> bool:
	var plain: InterchangeData = _station()
	var comfortable: InterchangeData = _station()
	var normal: float = GameConstants.PASSENGER_PATIENCE_SECONDS
	comfortable.add_benefit(StationBenefit.of(normal, 0.0, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var gone: Array[int] = []
	for station: InterchangeData in [plain, comfortable]:
		station.inventory.change_stack(&"passenger", TARGET, 1000)
		gone.append(StationGoodsSpawner.send_home([station] as Array[InterchangeData], null, normal, rng))
	# Expected 632 and 393 of 1000, each give or take about 15.
	check(absi(gone[0] - 632) < 80, "Without buildings 63 %% gave up: %d of 1000" % gone[0])
	check(absi(gone[1] - 393) < 80, "With twice the patience 39 %% gave up: %d of 1000" % gone[1])
	return true


func _connect(station: InterchangeData, type_key: String) -> IndustryData:
	var industry := IndustryData.new(type_key, Vector3.ZERO, GameTypes.get_ind_type(type_key))
	station.connections.connect_industry(industry)
	return industry

func test_sharing_default() -> bool:
	for case: Array in [[["BIG_STORE"], true], [["SMALL_STORE", "RESTAURANT"], true], [["BIG_STORE", "COAL_MINE"], true],
			[["BIG_STORE", "COAL_PLANT"], false], [["BAKERY"], false], [["COAL_MINE"], false], [[], false]]:
		var station: InterchangeData = _station()
		for key: String in case[0]:
			_connect(station, key)
		check(station.shares_room() == case[1] and station.inventory.shares.is_empty() != case[1], "Sharing at %s: %s" % [case[0], case[1]])
	var chosen: InterchangeData = _station()
	_connect(chosen, "BIG_STORE")
	chosen.share_room(false)
	_connect(chosen, "RESTAURANT")
	check(not chosen.shares_room() and chosen.inventory.shares.is_empty(), "The player's choice stays")
	return true

func test_shares() -> bool:
	var station: InterchangeData = _station()
	_connect(station, "BIG_STORE")
	check(station.inventory.shares.size() == 6 and station.inventory.shares[&"bread"] == 10.0, "Six goods get 10 each")
	station.add_benefit(StationBenefit.of(0.0, 0.0, 60.0))
	check(station.inventory.shares[&"bread"] == 20.0, "A goods shed raises every share")
	var inn: IndustryData = _connect(station, "RESTAURANT")
	check(station.inventory.shares.size() == 7, "The restaurant adds only the fish")
	station.connections.disconnect_industry(inn.station_connection)
	check(station.inventory.shares.size() == 6 and inn.station_connection == null, "It takes the fish along when it goes")
	var bakery: InterchangeData = _station()
	_connect(bakery, "BAKERY")
	bakery.share_room(true)
	check(bakery.inventory.shares.size() == 3 and bakery.inventory.shares[&"grains"] == 20.0, "A bakery shares by its inputs")
	return true

## Ticking the box in a full station throws nothing away, and the missing goods come in all the same.
func test_sharing_a_full_station() -> bool:
	var station: InterchangeData = _station()
	_connect(station, "BIG_STORE")
	station.share_room(false)
	var access := InventoryContainer.new()
	access.inventory = station.inventory
	station.inventory.add(&"coal", 60)
	check(access.free_capacity(&"bread") == 0.0, "Without shares the coal keeps the bread out")
	station.share_room(true)
	check(station.inventory.get_amount("coal") == 60.0 and access.free_capacity(&"coal") == 0.0, "The coal stays, but no more comes in")
	check(access.free_capacity(&"bread") == 10.0, "The bread gets its share")
	check(access.free_capacity(&"ore") == 0.0, "What nobody here needs still waits for free room")
	station.inventory.add(&"bread", 4)
	check(access.free_capacity(&"bread") == 6.0, "Its own stock counts")
	station.inventory.remove(&"coal", 55)
	check(access.free_capacity(&"coal") == 5.0, "Once enough is sold, coal comes in again")
	access.free()
	return true

## A fishery makes more than it uses, so it needs room for its fish.
func test_fishery_keeps_going() -> bool:
	var station: InterchangeData = _station()
	var fishery: IndustryType = _connect(station, "FISHERY").ind_type
	station.inventory.add(&"lumber", 60)
	station.share_room(true)
	check(station.inventory.shares.size() == 3 and station.inventory.shares[&"fish"] == 20.0, "Lumber, grain and fish get 20 each")
	station.inventory.add(&"grains", 20)
	for batch: int in 20:
		check(IndustryProduction.run_batch(fishery, station.inventory) == IndustryProduction.BatchResult.COMPLETED, "Batch %d finds room" % batch)
	check(IndustryProduction.run_batch(fishery, station.inventory) == IndustryProduction.BatchResult.STORAGE_FULL, "20 fish are enough")
	return true

func test_stock_view() -> bool:
	var station: InterchangeData = _station()
	_connect(station, "BIG_STORE")
	station.inventory.add(&"bread", 4)
	station.inventory.add(&"ore", 5)
	var stop := RoadStationData.new()
	stop.interchange = station
	var view: StationStockView = (load("res://scenes/ui/dialogs/station_info/station_stock_view.tscn") as PackedScene).instantiate()
	add_child(view)
	view.show_inventory(stop)
	var box: CheckBox = view.get_node("%ShareRoom")
	var list: ItemList = view.get_node("%InventoryList")
	check(box.visible and box.button_pressed, "The box is ticked at a shop")
	check(list.item_count == 7 and _texts(list).has("Bread · 4 / 10 · pays 415 DM (+19 %)") and _texts(list).has("Meat · 0 / 10 · pays 513 DM (+47 %)"),
		"Each share is shown, with the price: %s" % [_texts(list)])
	box.button_pressed = false
	check(not station.shares_room() and list.item_count == 7 and _texts(list).has("Bread · 4 · pays 415 DM (+19 %)") and _texts(list).has("5 × Ore"),
		"Unticked without shares; nobody here buys the ore: %s" % [_texts(list)])
	view.free()
	return true

func _texts(list: ItemList) -> Array[String]:
	var texts: Array[String] = []
	for index: int in list.item_count:
		texts.append(list.get_item_text(index))
	return texts
