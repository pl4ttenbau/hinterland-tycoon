extends RefCounted

const FixedPrices = preload("res://tests/fixed_prices.gd")
## ResidenceDialog: clicking a house shows its kind, town, residents and its station with the stops in
## reach. The other way round, a station's Coverage tab shows how many people live in its homes. No map: a town, houses and a station are made here; GlobalState is put back afterwards.

var tree: SceneTree
var passed: int = 0
var failed: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error(message)

func run(context: SceneTree) -> int:
	tree = context
	GameTypes.ensure_initialized()
	FixedPrices.apply()
	var old_towns: Array[TownData] = GlobalState.towns
	var old_mode: Enums.UiMode = UiState.ui_mode
	# New industries register with the spawner and in GlobalState.
	var old_spawner: IndustrySpawner = Managers.industries
	var old_industries: Array[IndustryData] = GlobalState.industries
	var spawner := IndustrySpawner.new()
	Managers.industries = spawner
	GlobalState.industries = [] as Array[IndustryData]
	for test: Callable in [_test_population, _test_connected, _test_unconnected, _test_open_station, _test_station_residents, _test_click, _test_nearest_shop, _test_shop_catalog, _test_shops_shown, _test_customers, _test_sale, _test_shop_money]:
		if await test.call() != true:
			check(false, "%s aborted" % test.get_method())
	GlobalState.towns = old_towns
	UiState.ui_mode = old_mode
	Managers.industries = old_spawner
	GlobalState.industries = old_industries
	spawner.free()
	print("Residence dialog tests: %d passed, %d failures" % [passed, failed])
	return 0 if failed == 0 else 1


#region Fixture
## A house of 6 + 2 people in a new town "Dolinsk", the only town of the session.
func _house() -> ResidenceBuildingData:
	var town := TownData.new()
	town.town_name = "Dolinsk"
	GlobalState.towns = [town] as Array[TownData]
	var type := ResBldType.new("test_house", "Village House", 6)
	type.pops = [6, 2] as Array[int]
	var house := ResidenceBuildingData.new(town.num, type)
	# The constructor registers every house in the session; this one is only for the test.
	GlobalState.res_blds.erase(house)
	return house

## Station "Dolinsk-HBF" with a rail and a road stop, both in reach of `house`.
func _connect(house: ResidenceBuildingData) -> InterchangeData:
	var station := InterchangeData.new()
	station.town_name = "Dolinsk"
	station.interchange_name = "HBF"
	for stop: AbstractStation in [RailStationData.new(), RoadStationData.new()]:
		stop.interchange = station
		station.stops.append(stop)
	house.connected_interchange = station
	house.reachable_stops.assign(station.stops)
	return station
#endregion


## Both population groups count; a house without a type is empty.
func _test_population() -> bool:
	var house := _house()
	check(house.population() == 8, "6 + 2 people: %d" % house.population())
	house.bld_type = null
	check(house.population() == 0, "Nobody lives in a house without a type")
	return true


func _test_connected() -> bool:
	var house := _house()
	var station := _connect(house)
	var dialog := ResidenceDialog.create(house)
	tree.root.add_child(dialog)
	await tree.process_frame
	check((dialog.get_node("%Headline") as Label).text == "Village House", "Headed with the kind of house")
	check((dialog.get_node("%TownValue") as Label).text == "Dolinsk", "Its town")
	check((dialog.get_node("%ResidentsValue") as Label).text == "8", "Its residents")
	check((dialog.get_node("%StationName") as Label).text == "Dolinsk-HBF", "Its station")
	var stops: ItemList = dialog.get_node("%ReachableStops")
	check(stops.item_count == 2, "Both stops in reach: %d" % stops.item_count)
	if stops.item_count == 2:
		check(stops.get_item_text(0) == StationStopsList.describe(station.stops[0])
			and stops.get_item_text(0).contains("rail"), "The rail stop first: %s" % stops.get_item_text(0))
		check(stops.get_item_text(1).begins_with("Road stop"), "Then the road stop: %s" % stops.get_item_text(1))
	check(not (dialog.get_node("%NoStation") as Label).visible, "No note about a missing station")
	dialog.free()
	return true


func _test_unconnected() -> bool:
	var house := _house()
	GlobalState.towns = [] as Array[TownData]
	var dialog := ResidenceDialog.create(house)
	tree.root.add_child(dialog)
	await tree.process_frame
	check((dialog.get_node("%NoStation") as Label).visible, "Says that no station is in reach")
	check(not (dialog.get_node("%ReachableStops") as ItemList).visible
		and not (dialog.get_node("%StationName") as Label).visible, "No empty station or list")
	check((dialog.get_node("%ShowStation") as Button).disabled and dialog.chosen_stop() == null,
		"Without a station there is nothing to open")
	check((dialog.get_node("%TownValue") as Label).text == "—", "A dash for an unknown town")
	dialog.free()
	return true


## A double-click on a stop, or "Show station…", opens the station dialog on top; closing it returns
## here with the station read again, as a stop may have been removed there.
func _test_open_station() -> bool:
	var house := _house()
	var station := _connect(house)
	var dialog := ResidenceDialog.create(house)
	tree.root.add_child(dialog)
	await tree.process_frame
	var stops: ItemList = dialog.get_node("%ReachableStops")
	var button: Button = dialog.get_node("%ShowStation")

	check(not button.disabled, "The station can be opened")
	button.pressed.emit()
	var opened := UiState.current_diag as StationInfoDialog
	check(opened != null and opened.stop == station.stops[0], "Nothing selected: opens at the nearest stop")
	if opened != null:
		opened.close_all()
		await tree.process_frame
	check(UiState.current_diag == dialog, "Closing it returns to the house")

	stops.select(1)
	check(dialog.chosen_stop() == station.stops[1], "The button follows the selected stop")
	stops.item_activated.emit(1)
	opened = UiState.current_diag as StationInfoDialog
	check(opened != null and opened.stop == station.stops[1], "A double-click opens that stop")
	# As if the player had removed the station there.
	house.connected_interchange = null
	house.reachable_stops.clear()
	if opened != null:
		opened.close_all()
		await tree.process_frame
	check((dialog.get_node("%NoStation") as Label).visible and button.disabled, "A removed station is gone from the house")
	dialog.free()
	return true


## The Coverage tab of the station dialog adds up the residents of the connected homes.
func _test_station_residents() -> bool:
	check(StationCoverageList.homes_label(12, 340) == "12 homes · 340 residents", "Homes and residents")
	check(StationCoverageList.homes_label(1, 1) == "1 home · 1 resident", "One of each")
	check(StationCoverageList.homes_label(0, 0) == "No connected homes", "None at all")

	var house := _house()
	var station := _connect(house)
	var views: Array[Residence3D] = []
	for index: int in range(3):
		var view := Residence3D.new()
		# The third home has no data yet: it counts as a home, but nobody lives there.
		if index < 2:
			view.res_bld_obj = house
		views.append(view)
		station.connections.connect_house(view)
	check(station.connections.residents() == 16, "Two homes of 8 people: %d" % station.connections.residents())
	var dialog := StationInfoDialog.create(station.stops[0])
	tree.root.add_child(dialog)
	await tree.process_frame
	var coverage: ItemList = dialog.get_node("%Coverage")
	check(coverage.get_item_text(0) == "3 homes · 16 residents", "The tab shows both: %s" % coverage.get_item_text(0))
	dialog.free()
	for view: Residence3D in views:
		view.free()
	return true


## A click on the house's body opens its dialog, but not while building tracks or roads.
func _test_click() -> bool:
	var view := Residence3D.new()
	view.res_bld_obj = _house()
	var body := ClickableCollider.new()
	view.add_child(body)
	tree.root.add_child(view)
	var handler := BaseEntityClickHandler.new()
	tree.root.add_child(handler)

	UiState.ui_mode = Enums.UiMode.BUILD_INFR
	handler.handle_click(body)
	check(UiState.current_diag == null, "No dialog while building")

	for mode: Enums.UiMode in Enums.UiMode.values():
		if mode != Enums.UiMode.BUILD_INFR:
			UiState.ui_mode = mode
			break
	check(handler.handle_click(body), "The click is handled")
	var dialog := UiState.current_diag as ResidenceDialog
	check(dialog != null and dialog.residence == view.res_bld_obj, "It opens the dialog of that house")
	check(not handler.handle_click(body), "No second dialog on top")
	if dialog != null:
		dialog.free()

	view.res_bld_obj = null
	check(not handler.handle_click(body) and UiState.current_diag == null, "A house without data opens nothing")
	handler.free()
	view.free()
	return true


#region Shops
func _shop(shop_name: String, metres: float, kind: StringName, radius: float) -> IndustryData:
	var type := IndustryType.new("TEST_SHOP", "Test shop")
	type.shop_kind = kind
	type.shop_radius = radius
	var shop := IndustryData.new(shop_name, Vector3(metres, 0, 0), type)
	shop.ind_name = shop_name
	return shop


## The nearest shop of the kind that reaches the house, whatever town it is in.
func _test_nearest_shop() -> bool:
	var home := Vector3.ZERO
	var none: Array[IndustryData] = []
	check(ShopFinder.nearest(home, EnumShopKind.STORE, none) == null, "No shops on the map")

	var mall := _shop("Mall", 900.0, EnumShopKind.STORE, 1000.0)
	var far := _shop("Far store", 600.0, EnumShopKind.STORE, 500.0)
	var inn := _shop("Inn", 50.0, EnumShopKind.RESTAURANT, 500.0)
	var mine := _shop("Mine", 10.0, &"", 500.0)
	var all: Array[IndustryData] = [mine, inn, far, mall]
	check(ShopFinder.nearest(home, EnumShopKind.STORE, all) == mall, "The big store reaches further than the small one")
	check(ShopFinder.nearest(home, EnumShopKind.RESTAURANT, all) == inn, "Restaurants are their own kind")

	var near := _shop("Near store", 500.0, EnumShopKind.STORE, 500.0)
	all.append(near)
	check(ShopFinder.nearest(home, EnumShopKind.STORE, all) == near, "The nearer one wins, right up to its radius")
	check(ShopFinder.nearest(Vector3(0, 400, 0), EnumShopKind.STORE, all) == near, "Height doesn't count")
	var twin := _shop("Twin store", -500.0, EnumShopKind.STORE, 500.0)
	near.num = 1001
	twin.num = 1002
	var tied: Array[IndustryData] = [twin, near]
	check(ShopFinder.nearest(home, EnumShopKind.STORE, tied) == near, "At the same distance the lower number")
	check(ShopFinder.nearest(Vector3.INF, EnumShopKind.STORE, all) == null, "No place, no shop")
	return true


## The real catalog marks the shops, and a broken definition is refused.
func _test_shop_catalog() -> bool:
	for expected: Array in [["SMALL_STORE", EnumShopKind.STORE, 500.0], ["BIG_STORE", EnumShopKind.STORE, 1000.0],
			["RESTAURANT", EnumShopKind.RESTAURANT, 500.0]]:
		var type: IndustryType = GameTypes.get_ind_type(expected[0])
		check(type != null and type.shop_kind == expected[1] and type.shop_radius == expected[2], "%s is a shop" % expected[0])
	check(not GameTypes.get_ind_type("COAL_PLANT").is_shop(), "A power plant is no shop")

	var catalog := IndustryRecipeCatalog.new()
	check(catalog._demand.read() == OK, "The residents' demand loads: %s" % catalog._demand.problem)
	check(ConsumptionDemandLoader.new().read("res://game/jsondata/goods.json") != OK, "Another file is refused")
	var seller := IndustryType.new("TEST", "Seller")
	check(catalog._read_shop({"kind": "STORE", "radius": 300, "goods": ["bread"]}, seller) and seller.is_shop(), "A valid shop loads")
	check(seller.requires.size() == 1 and seller.requires[0].amount > 0.0, "with the amount from the demand")
	for broken: Variant in [null, {}, {"kind": "STORE", "goods": ["bread"]}, {"kind": "KIOSK", "radius": 300, "goods": ["bread"]},
			{"kind": "STORE", "radius": 0, "goods": ["bread"]}, {"kind": "STORE", "radius": 300}, {"kind": "STORE", "radius": 300, "goods": ["ore"]}]:
		check(not catalog._read_shop(broken, IndustryType.new("TEST", "Broken")), "Refused: %s" % [broken])
	var maker := IndustryType.new("TEST", "Maker", null, 0, [], RecipeItem.of_dict({"bread": 1}))
	check(not catalog._read_shop({"kind": "STORE", "radius": 300, "goods": ["bread"]}, maker), "Something that produces is no shop")
	return true


func _test_shops_shown() -> bool:
	var house := _house()
	GlobalState.industries = [] as Array[IndustryData]
	_shop("Dolinsk Mall", 119.7, EnumShopKind.STORE, 1000.0)
	check(GlobalState.industries.size() == 1, "The shop is on the map")
	var dialog := ResidenceDialog.create(house, Vector3.ZERO)
	tree.root.add_child(dialog)
	await tree.process_frame
	check((dialog.get_node("%StoreValue") as Label).text == "Dolinsk Mall, 120 m",
		"The store with its distance: %s" % (dialog.get_node("%StoreValue") as Label).text)
	check((dialog.get_node("%RestaurantValue") as Label).text == "None nearby", "No restaurant")
	dialog.free()
	return true


## A shop's customers are the residents of the houses it is the nearest shop for. Each house has 8 people.
func _test_customers() -> bool:
	GlobalState.industries = [] as Array[IndustryData]
	var store := _shop("Store", 0.0, EnumShopKind.STORE, 500.0)
	var houses: Array[Residence3D] = []
	for metres: float in [100.0, 400.0, 600.0]:
		var view := Residence3D.new()
		view.res_bld_obj = _house()
		tree.root.add_child(view)
		view.global_position = Vector3(metres, 0, 0)
		houses.append(view)
	check(PopulationConsumptionManager.customers_of(store, houses, GlobalState.industries) == 16, "Two houses are in reach")

	var rival := _shop("Rival", 450.0, EnumShopKind.STORE, 500.0)
	_shop("Inn", 100.0, EnumShopKind.RESTAURANT, 500.0)
	check(PopulationConsumptionManager.customers_of(store, houses, GlobalState.industries) == 8, "A nearer store takes a house, a restaurant doesn't")
	check(PopulationConsumptionManager.customers_of(rival, houses, GlobalState.industries) == 16, "The rival gets the other two")
	var mine := _shop("Mine", 0.0, &"", 500.0)
	check(PopulationConsumptionManager.customers_of(mine, houses, GlobalState.industries) == 0, "Nobody shops at a mine")
	for view: Residence3D in houses:
		view.free()
	return true


## A shop sells what its customers want in one game hour, and nothing without customers.
func _test_sale() -> bool:
	GlobalState.industries = [] as Array[IndustryData]
	var old_houses: Array[Residence3D] = GlobalState.res_bld_containers
	GlobalState.res_bld_containers = [] as Array[Residence3D]
	var store := _shop("Store", 0.0, EnumShopKind.STORE, 500.0)
	store.ind_type.requires = RecipeItem.of_dict({"bread": 0.9, "meat": 0.9})
	store.ind_type.batch_seconds = GameClock.configured_minutes_per_day() * 60.0 / 24.0
	var station := InterchangeData.new()
	station.connections.connect_industry(store)
	station.inventory.amount_max = 60.0
	check(station.inventory.add(&"bread", 10.0), "There is bread, but no meat")
	var view := Industry3D.new()
	view.industry = store
	check(PopulationConsumptionManager.sell(view) == IndustryProduction.BatchResult.NO_CUSTOMERS, "Nobody lives here")

	var home := Residence3D.new()
	home.res_bld_obj = _house()
	tree.root.add_child(home)
	GlobalState.res_bld_containers = [home] as Array[Residence3D]
	check(PopulationConsumptionManager.sell(view) == IndustryProduction.BatchResult.COMPLETED, "The bread sells without the meat")
	var sold: float = 10.0 - station.inventory.get_amount("bread")
	check(absf(sold - 8 * 0.9 / 100.0 / 24.0) < 0.0001, "8 people buy their share of an hour: %f" % sold)
	GlobalState.res_bld_containers = old_houses
	home.free()
	view.free()
	return true


## Two stores at one station: each sells only its own bread, and earns 20 % more than it paid for it, as the town is poor.
## Half of that goes to the town of its customers (8b).
func _test_shop_money() -> bool:
	GlobalState.industries = [] as Array[IndustryData]
	var old_houses: Array[Residence3D] = GlobalState.res_bld_containers
	var old_player: PlayerAvatar = GlobalState.player
	var player := PlayerAvatar.new()
	GlobalState.player = player
	var store := _shop("Store", 0.0, EnumShopKind.STORE, 500.0)
	store.ind_type.requires = RecipeItem.of_dict({"bread": 0.9})
	store.ind_type.batch_seconds = GameClock.configured_minutes_per_day() * 60.0 / 24.0
	var rival: OwnerData = OwnerData.of(EnumOwnerKind.INDUSTRY, "Rival", 0.0)
	var station := InterchangeData.new()
	station.connections.connect_industry(store)
	var stock: GoodsInventory = station.inventory
	stock.amount_max = 60.0
	var view := Industry3D.new()
	view.industry = store
	var home := Residence3D.new()
	home.res_bld_obj = _house()
	tree.root.add_child(home)
	GlobalState.res_bld_containers = [home] as Array[Residence3D]
	var each_time: float = 8 * 0.9 / 100.0 / 24.0

	var empty_price: float = IndustryPrices.paid(store, stock, &"bread")
	stock.change_stack(&"bread", -1, 10.0, rival, 3000.0)
	check(is_equal_approx(IndustryPrices.paid(store, stock, &"bread"), empty_price), "The rival's bread doesn't lower what the store pays")
	check(PopulationConsumptionManager.sell(view) == IndustryProduction.BatchResult.MISSING_INPUTS, "The store has nothing to sell")

	var before: float = store.wealth
	stock.change_stack(&"bread", -1, 1.0, store.as_owner, 400.0)
	check(IndustryPrices.paid(store, stock, &"bread") < empty_price, "Its own does")
	check(PopulationConsumptionManager.sell(view) == IndustryProduction.BatchResult.COMPLETED, "It sells its own bread")
	check(absf(store.wealth - before - each_time * 400.0 * 1.1) < 0.001, "and earns 20 %% more than it paid, half of it for the town: %f" % (store.wealth - before))
	check(is_equal_approx(stock.owners.amount_of(&"bread", rival), 10.0) and rival.money == 0.0, "The rival's bread is still there")

	# Bread the player left there is paid for when it is sold, at the base price of 350 DM.
	stock.change_stack(&"bread", -1, -stock.owners.amount_of(&"bread", store.as_owner), store.as_owner)
	stock.change_stack(&"bread", -1, 1.0, player.company.as_owner)
	before = store.wealth
	var income: float = player.company.transport_income
	PopulationConsumptionManager.sell(view)
	check(absf(player.company.transport_income - income - each_time * 350.0) < 0.001, "The player is paid: %f" % (player.company.transport_income - income))
	check(absf(store.wealth - before - each_time * 350.0 * 0.1) < 0.001, "and the store keeps half of its 20 %%: %f" % (store.wealth - before))

	GlobalState.res_bld_containers = old_houses
	GlobalState.player = old_player
	home.free()
	view.free()
	player.free()
	return true
#endregion
