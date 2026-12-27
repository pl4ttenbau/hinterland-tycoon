## What a certain industry pays or wants for a good right now: GoodsPrice with its stock, its room and how long it has
## waited. The one place for this, so that the windows show exactly what is paid.
##
## Static and without a memory; ask again whenever the price is needed.
@icon("res://assets/icons/inventory/industry_prices.svg")
class_name IndustryPrices extends RefCounted

## Halvings in affordable(): exact to a millionth of the load.
const STEPS: int = 20


## What `industry` pays in DM for `amount` more units of `good`, brought into its storage `stock`; -1 when it doesn't
## need it. `in_before`: that much enters the stock first, as part of the same load.
static func paid(industry: IndustryData, stock: GoodsInventory, good: StringName, amount: float = 1.0,
		in_before: float = 0.0) -> float:
	if stock == null or not _has(industry, good, true):
		return -1.0
	return GoodsPrice.paid_by_buyer(_base(good), amount, industry.usable_stock(stock, good) + in_before,
		_room(industry, stock, good, true),
		industry.waiting.days(good, GoodsWaiting.now_minutes()))


## What `industry` wants in DM for `amount` units of `good` out of its storage `stock`; -1 when it doesn't make it.
## `out_before`: that much leaves the stock first, as part of the same load.
static func wanted(industry: IndustryData, stock: GoodsInventory, good: StringName, amount: float = 1.0,
		out_before: float = 0.0) -> float:
	if stock == null or not _has(industry, good, false):
		return -1.0
	return GoodsPrice.wanted_by_producer(_base(good), amount, maxf(0.0, stock.stack_amount(good) - out_before),
		_room(industry, stock, good, false),
		industry.waiting.days(good, GoodsWaiting.now_minutes()))


## How much of `amount` units of `good` the `industry` has the money for, after `in_before` has entered: all of it, or as
## many tenths of a unit as it can pay. 0 when it doesn't need the good.
static func affordable(industry: IndustryData, stock: GoodsInventory, good: StringName, amount: float, in_before: float = 0.0) -> float:
	var whole: float = paid(industry, stock, good, amount, in_before)
	if whole < 0.0:
		return 0.0
	if not industry.pays_from_account() or whole <= industry.wealth:
		return amount
	# Each unit pays less than the one before, so there is no simple division. Halving finds the limit.
	var enough: float = 0.0
	var too_much: float = amount
	for step: int in STEPS:
		var middle: float = (enough + too_much) / 2.0
		if paid(industry, stock, good, middle, in_before) <= industry.wealth:
			enough = middle
		else:
			too_much = middle
	return floorf(enough * 10.0) / 10.0


## Who pays the most among all industries that use the storage `stock`, wherever it is; null when none needs `good`.
## For a load of `amount`, after `in_before` has entered. A shop short of money only counts with what it can pay, so one
## with money comes first.
static func buyer_of_load(stock: GoodsInventory, good: StringName, amount: float, in_before: float = 0.0) -> IndustryData:
	var best: float = -1.0
	var buyer: IndustryData = null
	for industry: IndustryData in TransportCredit.industries_at(stock.get_instance_id()):
		if not _has(industry, good, true):
			continue
		var price: float = paid(industry, stock, good, affordable(industry, stock, good, amount, in_before), in_before)
		if price > best:
			best = price
			buyer = industry
	return buyer


## The lowest price among all industries that use the storage `stock` and make `good`; -1 when none does.
static func wanted_for_load(stock: GoodsInventory, good: StringName, amount: float, out_before: float = 0.0) -> float:
	var best: float = -1.0
	for industry: IndustryData in TransportCredit.makers_at(stock.get_instance_id(), good):
		var price: float = wanted(industry, stock, good, amount, out_before)
		if price >= 0.0 and (best < 0.0 or price < best):
			best = price
	return best


## What `industry` pays its neighbours for `amount` of `good` that they made at the same station and it uses now: what
## they want for it from anyone. 0 when nobody there makes it, or `industry` does so itself. `out_before` as in wanted().
static func paid_to_neighbours(industry: IndustryData, stock: GoodsInventory, good: StringName, amount: float, out_before: float = 0.0) -> float:
	if industry == null or _has(industry, good, false):
		return 0.0
	return maxf(0.0, wanted_for_load(stock, good, amount, out_before))


## What an industry pays in DM for `amount` of `good` that the company had left in the storage `stock`: the base price.
## But where the good is also made, only the least a producer ever wants. Otherwise the company could buy it there, put
## it down again and sell it for more without moving it.
static func paid_for_leftover(stock: GoodsInventory, good: StringName, amount: float) -> float:
	var made_here: bool = not TransportCredit.makers_at(stock.get_instance_id(), good).is_empty()
	return _base(good) * amount * (GoodsPrice.PRODUCER_FULL - GoodsPrice.BY_WAITING_MAX if made_here else 1.0)


## The best price among the industries at a station that need `good`; -1 when none does.
static func paid_at(connections: StationConnections, stock: GoodsInventory, good: StringName, amount: float = 1.0) -> float:
	var best: float = -1.0
	for connection: StationIndustryConnection in connections.industries:
		best = maxf(best, paid(connection.industry, stock, good, amount))
	return best


## The lowest price among the industries at a station that make `good`; -1 when none does.
static func wanted_at(connections: StationConnections, stock: GoodsInventory, good: StringName, amount: float = 1.0) -> float:
	var best: float = -1.0
	for connection: StationIndustryConnection in connections.industries:
		var price: float = wanted(connection.industry, stock, good, amount)
		if price >= 0.0 and (best < 0.0 or price < best):
			best = price
	return best


## How many units count as a full storage: the good's share where the station shares its room, else an equal part for
## each good the industry needs (or makes). Otherwise a factory with three inputs would never look full.
static func _room(industry: IndustryData, stock: GoodsInventory, good: StringName, needed: bool) -> float:
	if stock.shares.has(good):
		return stock.shares[good]
	var rows: Array[RecipeItem] = industry.ind_type.requires if needed else industry.ind_type.produces
	return stock.capacity() / maxi(1, rows.size())


static func _has(industry: IndustryData, good: StringName, needed: bool) -> bool:
	if industry == null or industry.ind_type == null or _base(good) <= 0.0:
		return false
	var rows: Array[RecipeItem] = industry.ind_type.requires if needed else industry.ind_type.produces
	return rows.any(func(row: RecipeItem) -> bool: return StringName(row.good) == good)


## 0 for passengers and unknown goods.
static func _base(good: StringName) -> float:
	var type: GoodsType = GameTypes.resource_types.get(good)
	return type.price if type != null else 0.0
