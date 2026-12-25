## What buildings do for a station: longer patience and more room (StationBenefit, InterchangeData).
## godot --headless --path . --script res://tests/station_benefit_test.gd -- --no-mcp
extends Node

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
	for method: String in ["test_adding_up", "test_room", "test_production_uses_the_room", "test_patience"]:
		check(call(method) == true, method + " completes without a runtime error")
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
	recipe.produces.append(TransformedGood.new("coal", 10.0))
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
