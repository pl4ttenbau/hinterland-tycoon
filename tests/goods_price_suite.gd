## Prices of cargo by stock and waiting (GoodsPrice), how long industries wait (GoodsWaiting), and the base prices of the
## goods.
## godot --headless --path . --script res://tests/goods_price_test.gd -- --no-mcp
extends Node

const BREAD: float = 350.0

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
	for method: String in ["test_base_prices", "test_buyer", "test_producer", "test_limits", "test_splitting", "test_waiting", "test_shop_waits"]:
		check(call(method) == true, method + " completes without a runtime error")
	print("Goods price tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

func test_base_prices() -> bool:
	for good: BaseGoodsType in BaseGoodsType.get_all():
		check((good.price > 0.0) == good.is_cargo(), "%s: cargo has a price, passengers don't" % good.key)
	check(BaseGoodsType.get_by_key(&"bread").price == BREAD, "Bread costs 350")
	for broken: Dictionary in [{"key": "milk", "category": "LIQUID"}, {"key": "milk", "category": "LIQUID", "price": 0},
			{"key": "milk", "category": "LIQUID", "price": "much"}, {"key": "tourist", "category": "PASSENGER", "price": 5}]:
		check(not GoodsTypesLoader._row_problem(broken, RegEx.create_from_string(GoodsTypesLoader.KEY_PATTERN)).is_empty(), "Refused: %s" % broken)
	return true

func test_buyer() -> bool:
	_near(GoodsPrice.paid_by_buyer(BREAD, 12, 0, 20), 5418, "Empty shelf")
	_near(GoodsPrice.paid_by_buyer(BREAD, 12, 0, 20, 5), 5838, "Empty for 5 days")
	_near(GoodsPrice.paid_by_buyer(BREAD, 12, 0, 20, 50), 5838, "Waiting has a limit")
	_near(GoodsPrice.paid_by_buyer(BREAD, 12, 8, 20), 4242, "Nearly half full")
	_near(GoodsPrice.paid_by_buyer(BREAD, 1, 40, 20), 280, "More than full still pays 80 %")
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
	var sawmill := IndustryType.new("TEST", "Sawmill", null, 0, TransformedGood.of_dict({"lumber": 9}), TransformedGood.of_dict({"boards": 3}))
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
	return true
