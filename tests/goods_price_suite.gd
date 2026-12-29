## Prices of cargo by stock and waiting (GoodsPrice), how long industries wait (GoodsWaiting), and the base prices of the
## goods.
## godot --headless --path . --script res://tests/goods_price_test.gd -- --no-mcp
extends Node

const FixedPrices = preload("res://tests/fixed_prices.gd")
const BREAD: float = FixedPrices.FOOD_AND_TOOLS

var failures: int = 0
var checks: int = 0

func _ready() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _near(value: float, expected: float, message: String) -> void:
	check(absf(value - expected) < 0.05, "%s: %f, expected %f" % [message, value, expected])

func _run() -> void:
	get_tree().create_timer(30.0).timeout.connect(func() -> void: get_tree().quit(1))
	check(GameTypes.ensure_initialized() == OK, "Goods are known")
	for method: String in ["test_base_prices", "test_buyer", "test_producer", "test_limits", "test_splitting", "test_waiting", "test_shop_waits", "test_industry_prices"]:
		check(call(method) == true, method + " completes without a runtime error")
	print("Goods price tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

func test_base_prices() -> bool:
	for good: GoodsType in GoodsType.get_all():
		check((good.price > 0.0) == good.is_cargo(), "%s: cargo has a price, passengers don't" % good.key)
	for broken: Dictionary in [{"key": "milk", "category": "LIQUID"}, {"key": "milk", "category": "LIQUID", "price": 0},
			{"key": "milk", "category": "LIQUID", "price": "much"}, {"key": "tourist", "category": "PASSENGER", "price": 5}]:
		check(not GoodsTypesLoader._row_problem(broken, RegEx.create_from_string(GoodsTypesLoader.KEY_PATTERN)).is_empty(), "Refused: %s" % broken)
	# The catalog has been checked; the amounts in the other tests need prices that stay.
	FixedPrices.apply()
	return true

func test_buyer() -> bool:
	_near(GoodsPrice.paid_by_buyer(BREAD, 12, 0, 20), 5418, "Empty shelf")
	_near(GoodsPrice.paid_by_buyer(BREAD, 12, 0, 20, 5), 5838, "Empty for 5 days")
	_near(GoodsPrice.paid_by_buyer(BREAD, 12, 0, 20, 50), 5838, "Waiting has a limit")
	_near(GoodsPrice.paid_by_buyer(BREAD, 12, 8, 20), 4242, "Nearly half full")
	_near(GoodsPrice.paid_by_buyer(BREAD, 1, 40, 20), 280, "More than full still pays 80 %")
	_near(GoodsPrice.paid_by_residents(1000, 0.0), 1200, "Poor residents pay the shop 20 % more")
	_near(GoodsPrice.paid_by_residents(1000, 0.5), 1275, "In between")
	_near(GoodsPrice.paid_by_residents(1000, 1.0), 1350, "Rich ones 35 %")
	check(GoodsPrice.paid_by_buyer(BREAD, 0, 0, 20) == 0.0 and GoodsPrice.paid_by_buyer(BREAD, -3, 0, 20) == 0.0, "Nothing brought, nothing paid")
	return true

func test_producer() -> bool:
	_near(GoodsPrice.wanted_by_producer(BREAD, 12, 12, 60), 4746, "Nearly empty")
	_near(GoodsPrice.wanted_by_producer(BREAD, 12, 60, 60), 2394, "Full")
	_near(GoodsPrice.wanted_by_producer(BREAD, 12, 60, 60, 3), 2142, "Full for 3 days")
	_near(GoodsPrice.wanted_by_producer(BREAD, 12, 60, 60, 99), 1974, "Waiting has a limit here too")
	return true

## Whatever the stocks and waiting times, prices stay within their range. Good trips earn, bad ones lose money.
func test_limits() -> bool:
	_near(GoodsPrice.paid_by_buyer(100, 0.001, 0, 60, 99) / 0.001, 160, "At most 160 %")
	_near(GoodsPrice.wanted_by_producer(100, 0.001, 60, 60, 99) / 0.001, 40, "At least 40 %")
	_near(GoodsPrice.paid_by_buyer(100, 1, 200, 60), 80, "At least 80 %")
	_near(GoodsPrice.wanted_by_producer(100, 0.001, 0.001, 60) / 0.001, 120, "At most 120 %")
	check(GoodsPrice.paid_by_buyer(100, 12, 24, 60) > GoodsPrice.wanted_by_producer(100, 12, 36, 60), "An average trip earns")
	check(GoodsPrice.paid_by_buyer(100, 12, 48, 60) < GoodsPrice.wanted_by_producer(100, 12, 12, 60), "From an empty producer to a full shop it loses")
	return true

## Many small loads cost and bring the same as one big one, also across the point where the storage is full.
func test_splitting() -> bool:
	var paid: float = 0.0
	var wanted: float = 0.0
	for unit: int in 12:
		paid += GoodsPrice.paid_by_buyer(BREAD, 1, 14 + unit, 20, 2)
		wanted += GoodsPrice.wanted_by_producer(BREAD, 1, 26 - unit, 20, 2)
	_near(paid, GoodsPrice.paid_by_buyer(BREAD, 12, 14, 20, 2), "Selling one by one")
	_near(wanted, GoodsPrice.wanted_by_producer(BREAD, 12, 26, 20, 2), "Buying one by one")
	return true


const DAY: float = GameClock.MINUTES_PER_DAY

func _stock() -> GoodsInventory:
	var stock := GoodsInventory.new()
	stock.amount_max = 60.0
	return stock

## A sawmill waits for lumber while there isn't enough for a batch, and for someone to fetch its boards while it has some.
func test_waiting() -> bool:
	var sawmill := IndustryType.new("TEST", "Sawmill", null, 0, RecipeItem.of_dict({"lumber": 9}), RecipeItem.of_dict({"boards": 3}))
	var stock: GoodsInventory = _stock()
	var waiting := GoodsWaiting.new()
	check(waiting.days(&"lumber", 5 * DAY) == 0.0, "Nothing known yet, no waiting")
	stock.add(&"lumber", 8)
	waiting.update(sawmill, stock, 1 * DAY)
	waiting.update(sawmill, stock, 2 * DAY)
	_near(waiting.days(&"lumber", 3.5 * DAY), 2.5, "8 lumber aren't enough, so it waits since day 1")
	check(waiting.days(&"boards", 3.5 * DAY) == 0.0, "It has no boards to fetch")
	stock.add(&"lumber", 1)
	stock.add(&"boards", 3)
	waiting.update(sawmill, stock, 4 * DAY)
	check(waiting.days(&"lumber", 5 * DAY) == 0.0, "Now it has enough")
	_near(waiting.days(&"boards", 6 * DAY), 2, "The boards wait since day 4")
	waiting.fetched(&"boards", 6 * DAY)
	waiting.update(sawmill, stock, 6.5 * DAY)
	_near(waiting.days(&"boards", 7 * DAY), 1, "Someone came on day 6; the rest waits from then on")
	waiting.fetched(&"lumber", 7 * DAY)
	check(waiting.days(&"lumber", 9 * DAY) == 0.0, "Fetching what it doesn't wait for changes nothing")
	return true

## A shop sells down to the last bit, so it only waits once a good is sold out.
func test_shop_waits() -> bool:
	var shop: IndustryType = GameTypes.get_ind_type("SMALL_STORE")
	var stock: GoodsInventory = _stock()
	var waiting := GoodsWaiting.new()
	stock.add(&"bread", 0.1)
	waiting.update(shop, stock, 0.0)
	check(waiting.days(&"bread", DAY) == 0.0 and waiting.days(&"milk", DAY) == 1.0, "There is some bread left, but no milk")

	# Two shops share a storage. The bread of one doesn't end the waiting of the other.
	var konsum: OwnerData = OwnerData.of(EnumOwnerKind.INDUSTRY, "Konsum", 0.0)
	var mall: OwnerData = OwnerData.of(EnumOwnerKind.INDUSTRY, "Mall", 0.0)
	var shared: GoodsInventory = _stock()
	shared.change_stack(&"bread", -1, 5, mall, 2000.0)
	var konsum_waits := GoodsWaiting.new()
	var mall_waits := GoodsWaiting.new()
	konsum_waits.update(shop, shared, 0.0, konsum)
	mall_waits.update(shop, shared, 0.0, mall)
	check(konsum_waits.days(&"bread", DAY) == 1.0 and mall_waits.days(&"bread", DAY) == 0.0, "The Konsum waits for bread, the mall doesn't")
	return true

## An industry's own price: by its stock, room and waiting, and only for goods it needs or makes.
func test_industry_prices() -> bool:
	var old_spawner: IndustrySpawner = Managers.industries
	var old_clock: GameClock = Managers.clock
	# New industries register with the spawner's store (IndustryData._autoregister()).
	var spawner := IndustrySpawner.new()
	Managers.industries = spawner
	var clock := GameClock.new()
	clock.elapsed_minutes = 0.0
	Managers.clock = clock
	var type := IndustryType.new("TEST", "Test mill", null, 0, RecipeItem.of_dict({"lumber": 9, "coal": 1}), RecipeItem.of_dict({"boards": 3}))
	var mill := IndustryData.new("TEST", Vector3.ZERO, type)
	var station := InterchangeData.new()
	station.connections.connect_industry(mill)
	var stock: GoodsInventory = station.inventory
	check(IndustryPrices.paid(mill, stock, &"bread") == -1.0 and IndustryPrices.wanted(mill, stock, &"lumber") == -1.0, "It doesn't trade in these")
	_near(IndustryPrices.paid(mill, stock, &"lumber", 30), 30 * 150 * 1.15, "Two inputs: 30 of 60 units fill its room for lumber")
	stock.add(&"boards", 60)
	_near(IndustryPrices.wanted(mill, stock, &"boards", 60), 60 * 250 * 0.85, "One product may fill all 60")
	mill.waiting.update(type, stock, 0.0)
	clock.elapsed_minutes = 3 * DAY
	_near(IndustryPrices.paid(mill, stock, &"lumber", 30), 30 * 150 * 1.21, "After 3 days it pays 6 % more")
	_near(IndustryPrices.wanted_at(station.connections, stock, &"boards", 60), 60 * 250 * 0.79, "and wants 6 % less")
	check(IndustryPrices.paid_at(station.connections, stock, &"boards") == -1.0, "Nobody here buys boards")

	var list := ItemList.new()
	add_child(list)
	InventoryPresentationHelper.fill_recipe_list(list, type.requires, stock, true, "batch", mill)
	check(list.get_item_text(0) == "9 × Lumber per batch · 0 in stock · pays 232 DM (+55 %), waiting 3 days", "In the window: %s" % list.get_item_text(0))
	var good_price: Color = list.get_theme_color(&"font_color", &"SuccessLabel")
	var bad_price: Color = list.get_theme_color(&"font_color", &"ErrorLabel")
	check(good_price != bad_price and list.get_item_custom_fg_color(0) == good_price, "A good price for selling is green")
	check(InventoryPresentationHelper.price_text(&"boards", 250.0) == "250 DM (±0 %)" and InventoryPresentationHelper.price_text(&"boards", 150.0) == "150 DM (−40 %)",
		"Written: %s" % InventoryPresentationHelper.price_text(&"boards", 150.0))
	# Boards at 80 %: good to buy, bad to sell. At 95 % the line keeps its colour, like the last one, which has none.
	var lines := ItemList.new()
	add_child(lines)
	for line: int in 4:
		lines.add_item("Boards")
	InventoryPresentationHelper.tint_price(lines, 0, &"boards", 200.0, false)
	InventoryPresentationHelper.tint_price(lines, 1, &"boards", 200.0, true)
	InventoryPresentationHelper.tint_price(lines, 2, &"boards", 237.5, true)
	check(lines.get_item_custom_fg_color(0) == good_price and lines.get_item_custom_fg_color(1) == bad_price, "Cheap boards are good to buy and bad to sell")
	check(lines.get_item_custom_fg_color(2) == lines.get_item_custom_fg_color(3), "Near the base price there is no colour")
	lines.free()
	list.free()
	check(DecimalStringHelper.money(12345.6) == "12.3K DM", "Written: %s" % DecimalStringHelper.money(12345.6))
	station.connections.clear_industries()
	Managers.industries = old_spawner
	Managers.clock = old_clock
	GlobalState.industries.erase(mill)
	clock.free()
	spawner.free()
	return true
