## How well towns are supplied (TownSupply, PopulationConsumptionManager).
## godot --headless --path . --script res://tests/town_supply_test.gd -- --no-mcp
extends Node

const FixedPrices = preload("res://tests/fixed_prices.gd")

const HOUR: float = 1.0 / 24.0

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
	var spawner := IndustrySpawner.new()
	Managers.industries = spawner
	for method: String in ["test_shares", "test_happiness", "test_fading", "test_wanted", "test_taxes", "test_prosperity", "test_budget", "test_shop_for_two_towns"]:
		check(call(method) == true, method + " completes without a runtime error")
	Managers.industries = null
	GlobalState.industries.clear()
	GlobalState.towns.clear()
	GlobalState.res_bld_containers.clear()
	spawner.free()
	print("Town supply tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

func _amounts(values: Dictionary) -> Dictionary[StringName, float]:
	var amounts: Dictionary[StringName, float] = {}
	for key: String in values:
		amounts[StringName(key)] = float(values[key])
	return amounts

func test_shares() -> bool:
	var supply := TownSupply.new()
	check(supply.share() == -1.0 and supply.share_of(&"bread") == -1.0, "Nothing to judge yet")
	supply.note_sold(&"bread", 4.0)
	supply.note_sold(&"bread", 2.0)
	supply.note_sold(&"milk", 5.0)
	check(supply.share() == -1.0, "Sales wait for the end of the period")
	supply.end_period(_amounts({"bread": 8, "milk": 1, "fish": 1}), HOUR)
	check(is_equal_approx(supply.share_of(&"bread"), 0.75), "6 of 8 bread")
	check(supply.share_of(&"milk") == 1.0 and supply.share_of(&"fish") == 0.0, "More than enough milk is 100 %, no fish is 0 %")
	check(is_equal_approx(supply.share(), 0.7), "7 of 10 units; the spare milk doesn't replace the bread: %f" % supply.share())
	check(supply.goods() == ([&"bread", &"fish", &"milk"] as Array[StringName]), "Sorted by name: %s" % [supply.goods()])
	return true

## Half transport, half supply; what nobody can judge yet is left out.
func test_happiness() -> bool:
	var town := TownData.new()
	check(town.happiness() == -1.0 and TownFigures.supply_text(town).is_empty(), "Nothing to judge yet")
	town.supply.note_sold(&"bread", 2.0)
	town.supply.end_period(_amounts({"bread": 4, "fish": 1}), HOUR)
	check(is_equal_approx(town.happiness(), 0.4), "Only the supply: %f" % town.happiness())
	town.picked_up = 8
	town.gave_up = 2
	check(is_equal_approx(town.happiness(), 0.6), "80 %% transport and 40 %% supply: %f" % town.happiness())
	check(TownFigures.supply_text(town) == "Bread 50% · Fish 0%", "Good by good: %s" % TownFigures.supply_text(town))
	return true

func test_fading() -> bool:
	var supply := TownSupply.new()
	for hour: int in 72:
		supply.note_sold(&"bread", 1.0)
		supply.end_period(_amounts({"bread": 1}), HOUR)
	check(is_equal_approx(supply.share(), 1.0), "Always served: 100 %")
	supply.end_period(_amounts({"bread": 1}), HOUR)
	check(supply.share() > 0.95, "One missed hour hardly shows: %f" % supply.share())
	for hour: int in 23:
		supply.end_period(_amounts({"bread": 1}), HOUR)
	check(supply.share() > 0.3 and supply.share() < 0.42, "After a day without bread about a third is left: %f" % supply.share())
	return true

## A town with one house of `people` at `metres` from the origin, as part of the session.
func _town(people: int, metres: float) -> TownData:
	var town := TownData.new()
	GlobalState.towns.append(town)
	var type := ResBldType.new("test_house", "House", people)
	type.pops = [people] as Array[int]
	var view := Residence3D.new()
	view.res_bld_obj = ResidenceBuildingData.new(town.num, type)
	GlobalState.res_blds.erase(view.res_bld_obj)
	add_child(view)
	view.global_position = Vector3(metres, 0, 0)
	town.add_res_bld(view)
	return town

func test_wanted() -> bool:
	var manager := PopulationConsumptionManager.new()
	add_child(manager)
	var town: TownData = _town(200, 5000.0)
	var empty := TownData.new()
	manager.note_wanted([town, empty] as Array[TownData])
	check(town.supply.share() == 0.0, "Without a shop they get nothing")
	check(town.supply.goods().has(&"fish") and town.supply.goods().has(&"machines"), "They want everything, also without a restaurant or big store")
	check(empty.supply.share() == -1.0, "Nobody lives here, nothing to judge")
	manager.free()
	return true

## 8c: the happier the town, the more taxes.
func test_taxes() -> bool:
	var manager := PopulationConsumptionManager.new()
	add_child(manager)
	var town: TownData = _town(200, 6000.0)
	check(town.collect_taxes(1.0) == 0.0 and town.wealth == 0.0, "Nothing to judge yet, no taxes")
	town.picked_up = 1
	check(is_equal_approx(town.collect_taxes(1.0), 60.0), "200 happy people pay 60 DM a day")
	# Without a shop, half of the happiness is gone. One hour of 30 DM a day.
	manager.end_period([town] as Array[TownData])
	check(absf(town.wealth - 61.25) < 0.001, "Every hour a part of it: %f" % town.wealth)
	town.picked_up = 0
	town.gave_up = 1
	manager.end_period([town] as Array[TownData])
	check(absf(town.wealth - 61.25) < 0.001, "An unhappy town gets nothing: %f" % town.wealth)
	manager.free()
	return true

## 8d: how rich a town is, and what a shop between a rich and a poor town goes by.
func test_prosperity() -> bool:
	var rich: TownData = _town(300, 7000.0)
	var poor: TownData = _town(100, 8000.0)
	check(rich.prosperity() == 0.0 and TownData.new().prosperity() == 0.0, "No money, or nobody there")
	rich.wealth = 750.0
	check(is_equal_approx(rich.prosperity(), 0.5), "Halfway with 2.50 DM each: %f" % rich.prosperity())
	rich.wealth = 5000.0
	check(rich.prosperity() == 1.0, "More than rich is rich")
	var by_town: Dictionary[int, int] = {rich.num: 300, poor.num: 100}
	var customers := ShopCustomers.of(by_town)
	check(is_equal_approx(customers.prosperity(), 0.75), "Three of four customers are rich: %f" % customers.prosperity())
	check(is_equal_approx(GoodsPrice.paid_by_residents(1000.0, customers.prosperity()), 1312.5), "They pay 31.25 % more")
	return true

## 8e: where a town's money came from in the last 24 hours, and the table in its window.
func test_budget() -> bool:
	var budget := TownBudget.new()
	budget.note(TownBudget.TAXES, 10.0, 0.0)
	budget.note(TownBudget.SHOPS, 80.0, 600.0)
	budget.note(TownBudget.TAXES, 5.0, 700.0)
	check(budget.last_day(TownBudget.TAXES, 1439.0) == 15.0 and budget.last_day(TownBudget.SHOPS, 1439.0) == 80.0, "Each source adds up by itself")
	check(budget.last_day(TownBudget.TAXES, 1440.0) == 5.0, "After 24 hours the first taxes are out")
	check(budget.last_day(TownBudget.SHOPS, 9000.0) == 0.0, "and later everything")

	var town: TownData = _town(300, 9000.0)
	town.earn(26.6, TownBudget.TAXES)
	town.earn(80.4, TownBudget.SHOPS)
	check(is_equal_approx(town.wealth, 107.0), "The wealth grows by both: %f" % town.wealth)
	town.wealth = 620.0
	var shown: PackedStringArray = TownBudgetTable.values(town, 0.0)
	check(shown == PackedStringArray(["620 DM", "1,500 DM", "", "27 DM", "80 DM", "107 DM"]), "The table: %s" % [shown])
	shown = TownBudgetTable.values(TownData.new(), 0.0)
	check(shown == PackedStringArray(["0 DM", "—", "", "0 DM", "0 DM", "0 DM"]), "A town without residents: %s" % [shown])
	check(TownBudgetTable.values(null, 0.0).size() == TownBudgetTable.LABELS.size(), "No town, only dashes")
	return true

## One small store between two towns, with bread only.
func test_shop_for_two_towns() -> bool:
	var manager := PopulationConsumptionManager.new()
	add_child(manager)
	var old_town: TownData = _town(300, 100.0)
	var new_town: TownData = _town(100, -100.0)
	var far: TownData = _town(100, 2000.0)
	var store := IndustryData.new("SMALL_STORE", Vector3.ZERO, GameTypes.get_ind_type("SMALL_STORE"))
	if not GlobalState.industries.has(store):
		GlobalState.industries.append(store)
	var station := InterchangeData.new()
	station.connections.connect_industry(store)
	station.inventory.add(&"bread", 50.0)
	var view := Industry3D.new()
	view.industry = store
	var towns: Array[TownData] = [old_town, new_town, far]
	for hour: int in 3:
		check(PopulationConsumptionManager.sell(view) == IndustryProduction.BatchResult.COMPLETED, "Bread sells")
		manager.note_wanted(towns)
	check(absf(old_town.supply.share_of(&"bread") - 1.0) < 0.001, "The bigger town gets its bread: %f" % old_town.supply.share_of(&"bread"))
	check(absf(new_town.supply.share_of(&"bread") - 1.0) < 0.001, "The smaller one too: %f" % new_town.supply.share_of(&"bread"))
	check(old_town.supply.share_of(&"meat") == 0.0, "No meat for anyone")
	# When there is too little, both towns get the same part of what they want. Here half an hour of milk.
	var hour_of_milk: float = 0.45 * 4.0 * 30.0 / (GameClock.configured_minutes_per_day() * 60.0)
	station.inventory.add(&"milk", hour_of_milk / 2.0)
	PopulationConsumptionManager.sell(view)
	manager.note_wanted(towns)
	check(old_town.supply.share_of(&"milk") > 0.0 and absf(old_town.supply.share_of(&"milk") - new_town.supply.share_of(&"milk")) < 0.001,
		"Scarce milk is shared fairly: %f and %f" % [old_town.supply.share_of(&"milk"), new_town.supply.share_of(&"milk")])
	check(far.supply.share() == 0.0, "The town far away gets nothing")

	# 8b: half of the profit goes to the towns, 3 : 1 like the customers. The bread so far had cost the shop nothing.
	check(old_town.wealth == 0.0, "No profit, no money for the town")
	station.inventory.change_stack(&"bread", -1, 1.0, store.as_owner, 400.0)
	var in_stock: float = station.inventory.get_amount("bread")
	var money: float = store.wealth
	PopulationConsumptionManager.sell(view)
	var profit: float = (in_stock - station.inventory.get_amount("bread")) * 400.0 * 0.2
	check(profit > 1.0 and absf(old_town.wealth - profit * 0.375) < 0.001 and absf(new_town.wealth - profit * 0.125) < 0.001,
		"Of %f DM profit the towns get %f and %f" % [profit, old_town.wealth, new_town.wealth])
	check(far.wealth == 0.0, "The town far away gets no money either")
	check(is_equal_approx(old_town.budget.last_day(TownBudget.SHOPS, 0.0), old_town.wealth), "Its window says that it came from the shops")
	check(absf(store.wealth - money - profit * 5.5) < 0.001, "The shop has the 400 per bread back, and half of the profit: %f" % (store.wealth - money))
	check(absf(store.sales.earned(0.0) - profit * 0.5) < 0.001, "Its window shows what it keeps: %f" % store.sales.earned(0.0))
	view.free()
	manager.free()
	return true
