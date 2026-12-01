extends RefCounted

const Result = IndustryProduction.BatchResult

var failures: int = 0
var checks: int = 0

func run() -> int:
	check(GameTypes.ensure_initialized() == OK, "The goods and recipe catalogs load")
	var cases: Array[Callable] = [
		test_missing_inputs,
		test_output_capacity,
		test_producer_and_consumer,
		test_consumer_wealth,
		test_mine_depletion,
		test_invalid_output,
		test_tagged_passengers,
		test_milk,
		test_town_pops,
	]
	for test: Callable in cases:
		check(test.call() == true, "%s completed" % test.get_method())
	print("Industry production tests: %d checks, %d failures" % [checks, failures])
	return 0 if failures == 0 else 1

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func make_inventory(capacity: float) -> GoodsInventory:
	var inventory := GoodsInventory.new()
	inventory.amount_max = capacity
	return inventory

func test_missing_inputs() -> bool:
	var inventory: GoodsInventory = make_inventory(20)
	inventory.add_goods_amount(GoodsAmount.new("lumber", 5))
	var recipe := IndustryType.new("TEST", "Test sawmill", null, 0, ["3xlumber", "3xlumber"], ["2xboards"])

	# Each input line fits alone. The whole batch needs six lumber.
	check(IndustryProduction.run_batch(recipe, inventory) == Result.MISSING_INPUTS, "Repeated inputs count toward one requirement")
	check(inventory.get_amount("lumber") == 5 and inventory.get_amount("boards") == 0, "Missing input leaves all stock untouched")
	return true

func test_output_capacity() -> bool:
	var inventory: GoodsInventory = make_inventory(5)
	inventory.add_goods_amount(GoodsAmount.new("coal", 5))
	var recipe := IndustryType.new("TEST", "Test converter", null, 0, ["1xcoal"], ["2xboards"])
	var observed_stock: Array[Vector2] = []
	var observe_stock: Callable = func() -> void:
		observed_stock.append(Vector2(inventory.get_amount("coal"), inventory.get_amount("boards")))
	inventory.goods_change.connect(observe_stock)

	check(IndustryProduction.run_batch(recipe, inventory) == Result.STORAGE_FULL, "The full output batch must fit")
	check(inventory.get_amount("coal") == 5 and observed_stock.is_empty(), "A full store keeps the inputs and emits no change")

	# With four coal in stock, the output fits only after consuming the input.
	inventory.remove_goods_amount(GoodsAmount.new("coal", 1))
	observed_stock.clear()
	check(IndustryProduction.run_batch(recipe, inventory) == Result.COMPLETED, "Inputs free space for the same batch")
	check(observed_stock == [Vector2(3, 2)] and inventory.amount_used == 5, "Observers receive one complete inventory update")
	inventory.goods_change.disconnect(observe_stock)
	return true

func test_producer_and_consumer() -> bool:
	var inventory: GoodsInventory = make_inventory(4)
	var mine: IndustryType = GameTypes.get_ind_type("COAL_MINE")
	var plant: IndustryType = GameTypes.get_ind_type("COAL_PLANT")

	check(IndustryProduction.run_batch(mine, inventory) == Result.COMPLETED, "A mine can produce without inputs")
	check(IndustryProduction.run_batch(mine, inventory) == Result.STORAGE_FULL, "A full mine stops producing")
	check(IndustryProduction.run_batch(plant, inventory) == Result.COMPLETED, "A coal plant can consume without outputs")
	check(inventory.get_amount("coal") == 0, "The plant removes its coal requirement")
	check(IndustryProduction.run_batch(plant, inventory) == Result.MISSING_INPUTS, "The plant needs another delivery")
	return true

func test_consumer_wealth() -> bool:
	var town := TownData.new()
	var inventory: GoodsInventory = make_inventory(20)
	var sawmill: IndustryType = GameTypes.get_ind_type("SAWMILL")
	var plant: IndustryType = GameTypes.get_ind_type("COAL_PLANT")
	inventory.add_goods_amount(GoodsAmount.new("lumber", 9))
	inventory.add_goods_amount(GoodsAmount.new("coal", 4))

	check(IndustryProduction.run_batch(sawmill, inventory, [], 1.0, town) == Result.COMPLETED,
		"The sawmill completes an intermediate batch")
	check(town.wealth == 0.0, "A recipe that produces anything earns no town wealth")
	check(IndustryProduction.run_batch(plant, inventory, [], 1.0, town) == Result.COMPLETED,
		"The power plant uses the coal at the end of its chain")
	check(is_equal_approx(town.wealth, 0.4), "Four consumed units earn 0.4 wealth")
	check(IndustryProduction.run_batch(plant, inventory, [], 1.0, town) == Result.MISSING_INPUTS,
		"The next batch waits for new coal")
	check(is_equal_approx(town.wealth, 0.4), "A failed batch cannot credit wealth again")
	return true


func test_mine_depletion() -> bool:
	var inventory: GoodsInventory = make_inventory(3.0)
	var recipe := IndustryType.new("TEST", "Test mine", null, 0, [], ["2xcoal"])
	var first := MineralReserve.new()
	first.remaining = 4.0
	var second := MineralReserve.new()
	second.remaining = 2.0
	var cells: Array[MineralReserve] = [first, second]
	inventory.change_stack(&"coal", -1, 3.0)
	var observed: Array[float] = []
	var record: Callable = func() -> void: observed.append(MineralReserve.total(cells))
	inventory.goods_change.connect(record)
	check(IndustryProduction.run_batch(recipe, inventory, cells, 2.0) == Result.STORAGE_FULL, "Full stock spends no reserves")
	check(is_equal_approx(MineralReserve.total(cells), 6.0) and observed.is_empty(), "A rejected batch publishes no reserve change")

	inventory.change_stack(&"coal", -1, -3.0, false)
	check(IndustryProduction.run_batch(recipe, inventory, cells, 2.0) == Result.COMPLETED, "Mine produces with a depletion factor")
	check(is_equal_approx(first.remaining, 4.0 / 3.0) and is_equal_approx(second.remaining, 2.0 / 3.0), "Each cell spends the same fraction of its reserves")
	check(observed.size() == 1 and is_equal_approx(observed[0], 2.0), "Listeners see reserves after the batch commits")

	check(IndustryProduction.run_batch(recipe, inventory, cells, 2.0) == Result.COMPLETED, "The final partial batch fits the remaining stock capacity")
	check(is_equal_approx(inventory.get_amount("coal"), 3.0) and MineralReserve.total(cells) == 0.0, "The final batch ships only the available coal")
	check(IndustryProduction.run_batch(recipe, inventory, cells, 2.0) == Result.DEPOSIT_EXHAUSTED and observed.size() == 2, "An exhausted deposit stops producing")
	inventory.goods_change.disconnect(record)
	return true

func test_invalid_output() -> bool:
	var inventory: GoodsInventory = make_inventory(10)
	inventory.add_goods_amount(GoodsAmount.new("lumber", 2))
	var invalid := IndustryType.new("TEST", "Invalid converter", null, 0, ["2xlumber"], ["1xboards", "1xunknown"])
	check(IndustryProduction.run_batch(invalid, inventory) == Result.INVALID_RECIPE, "Unknown output rejects the whole recipe")
	check(inventory.get_amount("lumber") == 2 and inventory.get_amount("boards") == 0, "Invalid output leaves inputs and other outputs untouched")
	return true

func test_tagged_passengers() -> bool:
	var inventory: GoodsInventory = make_inventory(10)
	inventory.change_stack(&"soldier", 17, 2)
	var passenger_consumer := IndustryType.new("TEST", "Passenger consumer", null, 0, ["1xsoldier"], [])
	check(IndustryProduction.run_batch(passenger_consumer, inventory) == Result.MISSING_INPUTS, "Destination-tagged passengers cannot satisfy recipes")
	check(inventory.stack_amount(&"soldier", 17) == 2, "The tagged batch remains available for its trip")
	return true

func test_milk() -> bool:
	var inventory: GoodsInventory = make_inventory(2)
	var milk: BaseGoodsType = GameTypes.resource_types.get(&"milk")
	check(milk != null and milk.res_cat == BaseGoodsType.ResourceCategory.LIQUID, "Milk is registered as liquid cargo")

	var recipe := IndustryType.new("TEST", "Test dairy", null, 0, [], ["1.5xmilk"])
	check(IndustryProduction.run_batch(recipe, inventory) == Result.COMPLETED, "Liquid recipes support fractional quantities")
	check(inventory.get_amount("milk") == 1.5, "The batch preserves the fractional output")
	return true


## A town's pops from the map ([peasants, bourgeois]) are stored by class and summed; without them all
## stay 0. Until 2026-12-01 TownData.of() set two fields the class never declared.
func test_town_pops() -> bool:
	var town: TownData = TownData.of("Pops town", Vector2.ZERO, [12, 3])
	check(town.peasant_pops == 12 and town.bourgeois_pops == 3 and town.totalPops == 15, "Pops are stored by class and summed")
	var empty: TownData = TownData.of("No pops", Vector2.ZERO)
	check(empty.peasant_pops == 0 and empty.bourgeois_pops == 0 and empty.totalPops == 0, "Without pops everything is 0")
	return true
