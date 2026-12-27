## How well towns are supplied (TownSupply, PopulationConsumptionManager).
## godot --headless --path . --script res://tests/town_supply_test.gd -- --no-mcp
extends Node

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
	# New industries register with the spawner's store (IndustryData._autoregister()).
	var spawner := IndustrySpawner.new()
	Managers.industries = spawner
	for method: String in ["test_shares", "test_happiness", "test_fading", "test_wanted", "test_shop_for_two_towns"]:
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
	var profit: float = (in_stock - station.inventory.get_amount("bread")) * 400.0 * 0.25
	check(profit > 1.0 and absf(old_town.wealth - profit * 0.375) < 0.001 and absf(new_town.wealth - profit * 0.125) < 0.001,
		"Of %f DM profit the towns get %f and %f" % [profit, old_town.wealth, new_town.wealth])
	check(far.wealth == 0.0, "The town far away gets no money either")
	check(absf(store.wealth - money - profit * 4.5) < 0.001, "The shop has the 400 per bread back, and half of the profit: %f" % (store.wealth - money))
	check(absf(store.sales.earned(0.0) - profit * 0.5) < 0.001, "Its window shows what it keeps: %f" % store.sales.earned(0.0))
	view.free()
	manager.free()
	return true
