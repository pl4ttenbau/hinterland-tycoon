extends RefCounted

const Result = IndustryProduction.BatchResult

var failures: int = 0
var checks: int = 0

func run() -> int:
	check(GameTypes.ensure_initialized() == OK, "The goods and recipe catalogs load")
	var cases: Array[Callable] = [
		test_recipe_rows,
		test_missing_inputs,
		test_output_capacity,
		test_producer_and_consumer,
		test_end_consumer,
		test_shop_sells_separately,
		test_resident_demand,
		test_pace,
		test_mine_depletion,
		test_boosts,
		test_boost_fallback,
		test_boosted_mine,
		test_boost_catalog,
		test_catalog_boosts,
		test_catalog_gains_value,
		test_estate_profiles,
		test_invalid_output,
		test_tagged_passengers,
		test_milk,
		test_livestock_chain,
		test_cement_works,
		test_builders_yard,
		test_printing_house,
		test_goods_chain,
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

## Recipes in code are built from RecipeItem rows (until 2026-12-07 strings like "2xgrains").
func test_recipe_rows() -> bool:
	var rows: Array[RecipeItem] = RecipeItem.of_dict({"grains": 2, "milk": 1.5})
	check(rows.size() == 2 and rows[0].good == "grains" and rows[0].amount == 2.0 \
		and rows[1].good == "milk" and rows[1].amount == 1.5, "of_dict() keeps keys, amounts and order")
	var recipe := IndustryType.new("TEST", "Test bakery", null, 0, rows, RecipeItem.of_dict({"bread": 1}))
	rows.append(RecipeItem.new("sugar", 1))
	check(recipe.requires.size() == 2, "A recipe keeps its own copy of the rows it was given")
	check(IndustryType.new("TEST", "Empty").requires.is_empty(), "Rows default to none")
	return true

func test_missing_inputs() -> bool:
	var inventory: GoodsInventory = make_inventory(20)
	inventory.add("lumber", 5)
	var lumber_twice: Array[RecipeItem] = [RecipeItem.new("lumber", 3), RecipeItem.new("lumber", 3)]
	var recipe := IndustryType.new("TEST", "Test sawmill", null, 0, lumber_twice, RecipeItem.of_dict({"boards": 2}))

	# Each input line fits alone. The whole batch needs six lumber.
	check(IndustryProduction.run_batch(recipe, inventory) == Result.MISSING_INPUTS, "Repeated inputs count toward one requirement")
	check(inventory.get_amount("lumber") == 5 and inventory.get_amount("boards") == 0, "Missing input leaves all stock untouched")
	return true

func test_output_capacity() -> bool:
	var inventory: GoodsInventory = make_inventory(5)
	inventory.add("coal", 5)
	var recipe := IndustryType.new("TEST", "Test converter", null, 0, RecipeItem.of_dict({"coal": 1}), RecipeItem.of_dict({"boards": 2}))
	var observed_stock: Array[Vector2] = []
	var observe_stock: Callable = func() -> void:
		observed_stock.append(Vector2(inventory.get_amount("coal"), inventory.get_amount("boards")))
	inventory.goods_change.connect(observe_stock)

	check(IndustryProduction.run_batch(recipe, inventory) == Result.STORAGE_FULL, "The full output batch must fit")
	check(inventory.get_amount("coal") == 5 and observed_stock.is_empty(), "A full store keeps the inputs and emits no change")

	# A full passenger allowance cannot block cargo production.
	inventory.add(&"passenger", 5)
	# With four coal in stock, the output fits only after consuming the input.
	inventory.remove("coal", 1)
	observed_stock.clear()
	check(IndustryProduction.run_batch(recipe, inventory) == Result.COMPLETED, "Inputs free space for the same batch")
	check(observed_stock == [Vector2(3, 2)] and inventory.amount_used == 10 and inventory.used_capacity(false) == 5, "Observers receive one complete inventory update")
	inventory.goods_change.disconnect(observe_stock)
	return true

func test_producer_and_consumer() -> bool:
	var inventory: GoodsInventory = make_inventory(4)
	var mine: IndustryType = GameTypes.get_ind_type("COAL_MINE")
	var plant: IndustryType = GameTypes.get_ind_type("COAL_PLANT")

	check(IndustryProduction.run_batch(mine, inventory) == Result.COMPLETED, "A mine can produce without inputs")
	check(IndustryProduction.run_batch(mine, inventory) == Result.STORAGE_FULL, "A full mine stops producing")
	check(IndustryProduction.run_batch(plant, inventory) == Result.COMPLETED, "A coal plant can consume without outputs")
	check(inventory.get_amount("coal") == 2, "The mine digs enough for two batches of the plant")
	check(IndustryProduction.run_batch(plant, inventory) == Result.COMPLETED, "The plant runs again on the rest")
	check(inventory.get_amount("coal") == 0, "The plant removes its coal requirement")
	check(IndustryProduction.run_batch(plant, inventory) == Result.MISSING_INPUTS, "The plant needs another delivery")
	return true

func test_end_consumer() -> bool:
	var inventory: GoodsInventory = make_inventory(20)
	var sawmill: IndustryType = GameTypes.get_ind_type("SAWMILL")
	var plant: IndustryType = GameTypes.get_ind_type("COAL_PLANT")
	inventory.add("lumber", 2)
	inventory.add("coal", 2)

	check(IndustryProduction.run_batch(sawmill, inventory) == Result.COMPLETED,
		"The sawmill completes an intermediate batch")
	check(IndustryProduction.run_batch(plant, inventory) == Result.COMPLETED,
		"The power plant uses the coal at the end of its chain")
	check(IndustryProduction.run_batch(plant, inventory) == Result.MISSING_INPUTS,
		"The next batch waits for new coal")
	return true


func test_mine_depletion() -> bool:
	var inventory: GoodsInventory = make_inventory(3.0)
	var recipe := IndustryType.new("TEST", "Test mine", null, 0, RecipeItem.of_dict({}), RecipeItem.of_dict({"coal": 2}))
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

	# Make room without telling the observer, which only watches the batch.
	inventory.goods_change.disconnect(record)
	inventory.change_stack(&"coal", -1, -3.0)
	inventory.goods_change.connect(record)
	check(IndustryProduction.run_batch(recipe, inventory, cells, 2.0) == Result.COMPLETED, "Mine produces with a depletion factor")
	check(is_equal_approx(first.remaining, 4.0 / 3.0) and is_equal_approx(second.remaining, 2.0 / 3.0), "Each cell spends the same fraction of its reserves")
	check(observed.size() == 1 and is_equal_approx(observed[0], 2.0), "Listeners see reserves after the batch commits")

	check(IndustryProduction.run_batch(recipe, inventory, cells, 2.0) == Result.COMPLETED, "The final partial batch fits the remaining stock capacity")
	check(is_equal_approx(inventory.get_amount("coal"), 3.0) and MineralReserve.total(cells) == 0.0, "The final batch ships only the available coal")
	check(IndustryProduction.run_batch(recipe, inventory, cells, 2.0) == Result.DEPOSIT_EXHAUSTED and observed.size() == 2, "An exhausted deposit stops producing")
	inventory.goods_change.disconnect(record)
	return true

## A bakery that makes 2 bread from 2 grains, made 50 % faster by fertilizer and 50 % by tools when
## they are in stock (economy 9, 5c: a boost raises the output of one batch).
func boosted_bakery(bread: float = 2.0) -> IndustryType:
	var requires: Array[RecipeItem] = [RecipeItem.new("grains", 2),
		RecipeItem.new("fertilizer", 1, 0.5), RecipeItem.new("tools", 1, 0.5)]
	return IndustryType.new("TEST", "Boosted bakery", null, 0, requires, RecipeItem.of_dict({"bread": bread}))

func test_boosts() -> bool:
	var inventory: GoodsInventory = make_inventory(50)
	var recipe: IndustryType = boosted_bakery()
	inventory.add("grains", 2)
	check(IndustryProduction.run_batch(recipe, inventory) == Result.COMPLETED, "Boosts are optional")
	check(inventory.get_amount("bread") == 2, "Without boosts the batch makes the plain output")

	inventory.add("grains", 2)
	inventory.add("fertilizer", 1)
	check(IndustryProduction.run_batch(recipe, inventory) == Result.COMPLETED, "A boosted batch runs")
	check(inventory.get_amount("bread") == 5 and inventory.get_amount("fertilizer") == 0, "One boost uses its good and adds 50 %")

	inventory.add("grains", 2)
	inventory.add("fertilizer", 1)
	inventory.add("tools", 1)
	IndustryProduction.run_batch(recipe, inventory)
	check(inventory.get_amount("bread") == 9 and inventory.get_amount("tools") == 0, "Two boosts add up to +100 %")

	inventory.add("grains", 2)
	inventory.add("fertilizer", 0.5)
	IndustryProduction.run_batch(recipe, inventory)
	check(inventory.get_amount("bread") == 11 and inventory.get_amount("fertilizer") == 0.5, "Too little of a boost good is not used")

	# A boost of a good the recipe also requires counts on top of the required amount.
	var grain_boost: Array[RecipeItem] = [RecipeItem.new("grains", 2), RecipeItem.new("grains", 2, 1.0)]
	var greedy := IndustryType.new("TEST", "Grain-hungry bakery", null, 0, grain_boost, RecipeItem.of_dict({"bread": 1}))
	var stock: GoodsInventory = make_inventory(50)
	stock.add("grains", 3)
	IndustryProduction.run_batch(greedy, stock)
	check(stock.get_amount("bread") == 1 and stock.get_amount("grains") == 1, "The required amount comes first")

	var shop_rows: Array[RecipeItem] = [RecipeItem.new("bread", 1), RecipeItem.new("tools", 1, 0.5)]
	var consumer := IndustryType.new("TEST", "Boosted shop", null, 0, shop_rows)
	check(IndustryProduction.run_batch(consumer, stock) == Result.INVALID_RECIPE, "A consumer has no output to boost")
	return true

func test_boost_fallback() -> bool:
	# 5 units of room: the plain batch (2 grains → 4 bread) fits, the boosted one (6 bread) does not.
	var inventory: GoodsInventory = make_inventory(5)
	inventory.add("grains", 2)
	inventory.add("fertilizer", 1)
	check(IndustryProduction.run_batch(boosted_bakery(4.0), inventory) == Result.COMPLETED, "A batch too big with its boost runs without it")
	check(inventory.get_amount("bread") == 4 and inventory.get_amount("fertilizer") == 1, "The unused boost stays in stock")
	return true

func test_boosted_mine() -> bool:
	var inventory: GoodsInventory = make_inventory(20)
	var requires: Array[RecipeItem] = [RecipeItem.new("tools", 1, 0.5)]
	var recipe := IndustryType.new("TEST", "Test mine", null, 0, requires, RecipeItem.of_dict({"coal": 2}))
	var reserve := MineralReserve.new()
	reserve.remaining = 10.0
	var cells: Array[MineralReserve] = [reserve]
	inventory.add("tools", 1)
	check(IndustryProduction.run_batch(recipe, inventory, cells, 1.0) == Result.COMPLETED, "A mine runs with a boost")
	check(inventory.get_amount("coal") == 3 and is_equal_approx(reserve.remaining, 7.0), "A boosted mine digs and ships 50 % more")
	return true

## Catalog rows carry "boost" only on inputs of industries that make something.
func test_boost_catalog() -> bool:
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(IndustryRecipeCatalog.INDUSTRIES_PATH))
	var farm: Dictionary = {"key": "BOOSTED", "display_name": "Boosted farm", "building_key": "windmill_2", "workers": 1,
		"requires": [{"good": "fertilizer", "amount": 1, "boost": 0.5}], "produces": [{"good": "grains", "amount": 4}]}
	var path: String = "/tmp/industry-boost-catalog-%d.json" % OS.get_process_id()
	var cases: Array = [
		[farm, true, "A boost input loads"],
		[_with(farm, "requires", [{"good": "fertilizer", "amount": 1, "boost": 0}]), false, "A zero boost is rejected"],
		[_with(farm, "requires", [{"good": "fertilizer", "amount": 1, "boost": "lots"}]), false, "A boost must be a number"],
		[_with(farm, "produces", [{"good": "grains", "amount": 4, "boost": 0.5}]), false, "Outputs cannot be boosts"],
		[_with(farm, "produces", []), false, "A consumer cannot have boosts"],
	]
	for case: Array in cases:
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return false
		file.store_string(JSON.stringify(rows + [case[0]]))
		file.close()
		var catalog := IndustryRecipeCatalog.new()
		check((catalog.read(IndustryRecipeCatalog.BUILDINGS_PATH, path) == OK) == case[1], case[2])
		if case[1]:
			var loaded: IndustryType = catalog.industries.back()
			check(loaded.requires[0].is_boost() and loaded.requires[0].boost == 0.5, "The boost factor is kept")
	DirAccess.remove_absolute(path)
	return true

## Fertilizer helps farms, tools help farms and mines; both stay optional (economy 9, 5d).
func test_catalog_boosts() -> bool:
	for key: String in ["FARM", "COAL_MINE", "IRON_MINE", "QUARRY"]:
		var industry: IndustryType = GameTypes.get_ind_type(key)
		check(industry != null and industry.requires.all(func(row: RecipeItem) -> bool: return row.is_boost()),
			"%s needs nothing and takes only boosts" % key)
		check(recipe_keys(key, true).has("tools"), "%s takes tools as a boost" % key)
	check(recipe_keys("FARM", true).has("fertilizer"), "Farms take fertilizer as a boost")
	return true

## At base prices a factory's products are worth more than what goes in, and each boost adds more than it costs (user,
## 2026-12-28). Until then 11 of 16 factories lost value, which nobody saw, as factories can't run out of money. For the
## numbers: python3 tools/economy/balance.py.
func test_catalog_gains_value() -> bool:
	for industry: IndustryType in GameTypes.industry_types:
		var made: float = _worth(industry.produces)
		# End consumers and shops make nothing that has a price; the barracks' soldiers have none either.
		if made <= 0.0:
			continue
		var needed: Array[RecipeItem] = industry.requires.filter(func(row: RecipeItem) -> bool: return not row.is_boost())
		check(made > _worth(needed), "%s makes goods worth %.0f DM out of %.0f DM" % [industry.key, made, _worth(needed)])
		for row: RecipeItem in industry.requires:
			if row.is_boost():
				var cost: float = _worth([row] as Array[RecipeItem])
				check(made * row.boost > cost, "%s: %s adds %.0f DM and costs %.0f DM" % [industry.key, row.good, made * row.boost, cost])
	return true

func _worth(rows: Array[RecipeItem]) -> float:
	var total: float = 0.0
	for row: RecipeItem in rows:
		total += GoodsType.get_by_key(StringName(row.good)).price * row.amount
	return total

func _with(row: Dictionary, field: String, value: Array) -> Dictionary:
	var copy: Dictionary = row.duplicate(true)
	copy[field] = value
	return copy

func test_invalid_output() -> bool:
	var inventory: GoodsInventory = make_inventory(10)
	inventory.add("lumber", 2)
	var invalid := IndustryType.new("TEST", "Invalid converter", null, 0, RecipeItem.of_dict({"lumber": 2}), RecipeItem.of_dict({"boards": 1, "unknown": 1}))
	check(IndustryProduction.run_batch(invalid, inventory) == Result.INVALID_RECIPE, "Unknown output rejects the whole recipe")
	check(inventory.get_amount("lumber") == 2 and inventory.get_amount("boards") == 0, "Invalid output leaves inputs and other outputs untouched")
	return true

func test_tagged_passengers() -> bool:
	var inventory: GoodsInventory = make_inventory(10)
	inventory.change_stack(&"soldier", 17, 2)
	var passenger_consumer := IndustryType.new("TEST", "Passenger consumer", null, 0, RecipeItem.of_dict({"soldier": 1}), RecipeItem.of_dict({}))
	check(IndustryProduction.run_batch(passenger_consumer, inventory) == Result.MISSING_INPUTS, "Destination-tagged passengers cannot satisfy recipes")
	check(inventory.stack_amount(&"soldier", 17) == 2, "The tagged batch remains available for its trip")
	return true

func test_milk() -> bool:
	var inventory: GoodsInventory = make_inventory(2)
	var milk: GoodsType = GameTypes.resource_types.get(&"milk")
	check(milk != null and milk.res_cat == GoodsType.ResourceCategory.LIQUID, "Milk is registered as liquid cargo")

	var recipe := IndustryType.new("TEST", "Test dairy", null, 0, RecipeItem.of_dict({}), RecipeItem.of_dict({"milk": 1.5}))
	check(IndustryProduction.run_batch(recipe, inventory) == Result.COMPLETED, "Liquid recipes support fractional quantities")
	check(inventory.get_amount("milk") == 1.5, "The batch preserves the fractional output")
	return true


## Ranches feed on grains and raise livestock plus some milk (no separate milkery, user 2026-12-07);
## butchers turn livestock into meat; milk goes to bakeries and stores.
func test_livestock_chain() -> bool:
	var livestock: GoodsType = GameTypes.resource_types.get(&"livestock")
	check(livestock != null and livestock.res_cat == GoodsType.ResourceCategory.FREIGHT, "Livestock is registered as freight")
	check(recipe_keys("RANCH", true) == ["grains"] and recipe_keys("RANCH", false) == ["livestock", "milk"],
		"The ranch turns grains into livestock and milk")
	check(recipe_keys("BUTCHER", true) == ["livestock"] and recipe_keys("BUTCHER", false) == ["meat"],
		"The butcher turns livestock into meat")
	for consumer: String in ["BAKERY", "SMALL_STORE", "BIG_STORE"]:
		check(recipe_keys(consumer, true).has("milk"), "%s takes milk" % consumer)
	return true


## Cement works burn quarry stone with gravel into concrete, the one good nothing made before (2026-12-07).
func test_cement_works() -> bool:
	check(recipe_keys("CEMENT_WORKS", true) == ["stone", "gravel"] and recipe_keys("CEMENT_WORKS", false) == ["concrete"],
		"Cement works turn stone and gravel into concrete")
	return true


## The builders' yard takes the building materials until towns use them to grow (economy 5b).
func test_builders_yard() -> bool:
	check(recipe_keys("BUILDERS_YARD", true) == ["bricks", "boards", "concrete"] and recipe_keys("BUILDERS_YARD", false).is_empty(),
		"The builders' yard consumes bricks, boards and concrete")
	return true


## The printing house takes paper; it prints for the towns around it and ships nothing.
func test_printing_house() -> bool:
	check(recipe_keys("PRINTING_HOUSE", true) == ["paper"] and recipe_keys("PRINTING_HOUSE", false).is_empty(),
		"The printing house consumes paper")
	return true


## A shop sells whatever it has, each good up to the recipe's amount; other consumers need the whole recipe.
func test_shop_sells_separately() -> bool:
	var goods: Array[RecipeItem] = RecipeItem.of_dict({"bread": 2, "meat": 2, "milk": 1})
	var shop := IndustryType.new("TEST", "Test shop", null, 0, goods)
	shop.shop_kind = EnumShopKind.STORE
	shop.shop_radius = 500.0
	var inventory: GoodsInventory = make_inventory(20)
	check(IndustryProduction.run_batch(shop, inventory) == Result.MISSING_INPUTS, "Empty shelves sell nothing")

	inventory.add("meat", 3)
	inventory.add("milk", 0.5)
	check(IndustryProduction.run_batch(shop, inventory) == Result.COMPLETED, "No bread doesn't stop the rest")
	check(is_equal_approx(inventory.get_amount("meat"), 1.0), "Meat sells at the recipe's speed")
	check(is_zero_approx(inventory.get_amount("milk")), "The last half unit of milk is sold")
	check(IndustryProduction.run_batch(shop, inventory) == Result.COMPLETED and is_zero_approx(inventory.get_amount("meat")),
		"Then the last meat")
	check(IndustryProduction.run_batch(shop, inventory) == Result.MISSING_INPUTS, "Sold out")

	var canteen := IndustryType.new("TEST", "Test canteen", null, 0, goods)
	inventory.add("meat", 3)
	check(IndustryProduction.run_batch(canteen, inventory) == Result.MISSING_INPUTS and inventory.get_amount("meat") == 3,
		"What is no shop still needs everything")
	return true


## What shops sell follows from their customers: a small store with 300 sells about 8 units a day.
func test_resident_demand() -> bool:
	for case: Array in [["SMALL_STORE", 300, 8.1], ["RESTAURANT", 300, 3.6], ["BIG_STORE", 900, 29.7]]:
		var day: IndustryType = GameTypes.get_ind_type(case[0]).sales_recipe(case[1], 1.0)
		check(is_equal_approx(_units(day), case[2]), "%s sells %.1f units a day to %d people: %.2f" % [case[0], case[2], case[1], _units(day)])
		check(day.is_shop(), "It still sells like a shop")
	var store: IndustryType = GameTypes.get_ind_type("SMALL_STORE")
	check(is_equal_approx(_units(store.sales_recipe(600, 1.0)), 16.2), "Twice the people buy twice as much")
	check(is_equal_approx(_units(store.sales_recipe(300, 0.5)), 4.05), "Half a day, half as much")
	check(is_equal_approx(_units(store), 2.7), "The catalog's own amounts stay as they are")
	return true

func _units(recipe: IndustryType) -> float:
	var total: float = 0.0
	for row: RecipeItem in recipe.requires:
		total += row.amount
	return total


## Whatever uses up a lot of goods runs or makes a lot once per game hour; farms and ranches every 5 seconds.
func test_pace() -> bool:
	for key: String in ["SMALL_STORE", "BIG_STORE", "RESTAURANT", "COAL_PLANT", "BUILDERS_YARD", "PRINTING_HOUSE",
			"BARRACKS", "SAWMILL", "BAKERY", "SMELTER", "COAL_MINE", "IRON_MINE", "QUARRY", "FOREST", "OIL_WELL"]:
		check(GameTypes.get_ind_type(key).batch_seconds == 30.0, "%s runs once per game hour" % key)
	for key: String in ["FARM", "RANCH"]:
		check(GameTypes.get_ind_type(key).batch_seconds == 5.0, "%s runs every 5 seconds" % key)
	var estate: IndustryType = GameTypes.get_ind_type("ESTATE")
	estate.batch_seconds = 7.0
	check(estate.recipe_for_site(1).batch_seconds == 7.0, "A site's own recipe keeps the pace")
	estate.batch_seconds = IndustryType.DEFAULT_BATCH_SECONDS
	return true


## Goods nobody makes or nobody takes yet (economy step 9). Each later step removes its entries; a new
## good outside this list must arrive with a producer and a consumer. Passenger kinds are left out:
## towns spawn them and stops take them, not industries.
const KNOWN_GAPS: Dictionary = {
	"no producer": [],
	# rail_tracks: to be used up when laying track, once the company has a warehouse (own topic).
	"no consumer": ["rail_tracks"],
}

func test_goods_chain() -> bool:
	var made: Dictionary = {}
	var taken: Dictionary = {}
	for industry: IndustryType in GameTypes.industry_types:
		for row: RecipeItem in industry.produces:
			made[row.good] = true
		for row: RecipeItem in industry.requires:
			taken[row.good] = true
	var gaps: Dictionary = {"no producer": [], "no consumer": []}
	for key: Variant in GameTypes.resource_types:
		var good: GoodsType = GameTypes.resource_types[key]
		if good.res_cat == GoodsType.ResourceCategory.PASSENGER:
			continue
		if not made.has(String(key)):
			gaps["no producer"].append(String(key))
		if not taken.has(String(key)):
			gaps["no consumer"].append(String(key))
	for kind: String in gaps:
		var found: Array = gaps[kind]
		var known: Array = KNOWN_GAPS[kind]
		for key: String in found:
			check(known.has(key), "%s has %s and is not a known gap" % [key, kind])
		for key: String in known:
			check(found.has(key), "%s is listed with %s but the gap is closed: drop it from KNOWN_GAPS" % [key, kind])
	return true


## The good keys of an industry's inputs (or outputs), in recipe order.
func recipe_keys(industry_key: String, inputs: bool) -> Array[String]:
	var keys: Array[String] = []
	for industry: IndustryType in GameTypes.industry_types:
		if industry.key == industry_key:
			for row: RecipeItem in (industry.requires if inputs else industry.produces):
				keys.append(row.good)
	return keys


func test_estate_profiles() -> bool:
	var estate: IndustryType = GameTypes.get_ind_type("ESTATE")
	check(estate != null and estate.building.key == "estate", "Estate uses its registered building")
	if estate == null:
		return false
	var mixes: Dictionary = {}
	for site_seed: int in range(32):
		var recipe: IndustryType = estate.recipe_for_site(site_seed)
		var repeat: IndustryType = estate.recipe_for_site(site_seed)
		var total: float = 0.0
		var goods: Array[String] = []
		check(recipe != estate and not recipe.produces.is_empty(), "Each estate gets a nonempty independent output recipe")
		check(recipe.produces.size() == repeat.produces.size(), "Recreating a site preserves the output mix")
		for index: int in recipe.produces.size():
			var output: RecipeItem = recipe.produces[index]
			total += output.amount
			goods.append(output.good)
			check(output.good == repeat.produces[index].good and is_equal_approx(output.amount, repeat.produces[index].amount), "The site's output quantities are reproducible")
		mixes[",".join(goods)] = true
		check(total >= 0.04 - 0.000001 and total <= 0.10 + 0.000001, "Combined production stays inside the estate's small capacity")
		var inventory: GoodsInventory = make_inventory(100)
		check(IndustryProduction.run_batch(recipe, inventory) == Result.COMPLETED and is_equal_approx(inventory.used_capacity(), total), "The estate produces the selected quantities through the ordinary batch runner")
	check(mixes.size() > 1, "Different sites produce different mixes")
	check(estate.produces.size() == 4, "Resolving sites leaves the catalog unchanged")
	check(GameTypes.get_ind_type("FARM").produces[0].amount == 0.12 and GameTypes.get_ind_type("RANCH").requires[0].amount == 0.09, "Early farm and ranch rates are reduced")
	return true
