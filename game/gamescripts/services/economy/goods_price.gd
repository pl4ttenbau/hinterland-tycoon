## What cargo costs: how much shops and factories pay for what they need, and how much producers want for what they make
## (user, 2026-12-26). It stays within 60 % of the good's base price (goods.json) and moves both ways:
## - stock: empty shelves pay well, full ones less than the base price; a full storage sells cheaply, a nearly empty one
##   wants more than the base price;
## - waiting: who has gone without a good for days pays a bit more, and who hasn't got rid of anything for days wants a
##   bit less.
## Buyers pay 80 to 160 %, producers want 40 to 120 %. The gap between them is what the carrier earns on average; a trip
## from an empty producer to a full shop still makes a loss. See doc/prices.md.
##
## Only the calculation. Who has how much in stock and has waited how long is up to the caller.
##
## A load changes the stock while it moves, and the price with it. So the amounts here are for the whole load, unit by
## unit: many small deliveries bring exactly as much as one big one.
@icon("res://assets/icons/inventory/goods_price.svg")
class_name GoodsPrice extends RefCounted

## All as parts of the base price: with nothing in stock and with a full storage.
const BUYER_EMPTY: float = 1.5
const BUYER_FULL: float = 0.8
const PRODUCER_EMPTY: float = 1.2
const PRODUCER_FULL: float = 0.5
## Each game day of waiting moves the price this much further, up for buyers and down for producers, up to the limit.
const BY_DAY_OF_WAITING: float = 0.02
const BY_WAITING_MAX: float = 0.1
## What a shop adds to what it paid, in a town without money and in a rich one (user, 2026-12-27; until then always 25 %).
const SHOP_MARGIN_POOR: float = 0.20
const SHOP_MARGIN_RICH: float = 0.35
## The part of a shop's profit that goes to the towns of its customers (user, 2026-12-27). It keeps the rest.
const TOWN_PART_OF_PROFIT: float = 0.5


## What a buyer pays for `amount` more units, in DM, with `stock` units there and `room` for that good in all, after
## `days` without it.
static func paid_by_buyer(base: float, amount: float, stock: float, room: float, days: float = 0.0) -> float:
	if amount <= 0.0:
		return 0.0
	var by_stock: float = lerpf(BUYER_EMPTY, BUYER_FULL, _mean_fill(stock, stock + amount, room))
	return base * amount * (by_stock + _by_waiting(days))


## What a producer wants for `amount` units out of its `stock`, in DM, after `days` without selling any.
static func wanted_by_producer(base: float, amount: float, stock: float, room: float, days: float = 0.0) -> float:
	if amount <= 0.0:
		return 0.0
	var by_stock: float = lerpf(PRODUCER_EMPTY, PRODUCER_FULL, _mean_fill(maxf(0.0, stock - amount), stock, room))
	return base * amount * (by_stock - _by_waiting(days))


## What residents pay a shop, in DM, for goods that cost it `cost`. They have no money of their own, so the shop simply
## earns it. `prosperity`: how rich their town is, 0 to 1 (TownData.prosperity()).
static func paid_by_residents(cost: float, prosperity: float) -> float:
	return cost * (1.0 + lerpf(SHOP_MARGIN_POOR, SHOP_MARGIN_RICH, clampf(prosperity, 0.0, 1.0)))


static func _by_waiting(days: float) -> float:
	return clampf(days * BY_DAY_OF_WAITING, 0.0, BY_WAITING_MAX)


## How full the storage is on average, 0 to 1, while the stock goes from `from` up to `to`. A storage can hold more than
## its room (GoodsInventory.shares); that counts as full.
static func _mean_fill(from: float, to: float, room: float) -> float:
	if room <= 0.0:
		return 1.0
	if is_equal_approx(from, to):
		return clampf(from / room, 0.0, 1.0)
	return (_fill_sum(to / room) - _fill_sum(from / room)) / ((to - from) / room)


## The fill added up from 0 to `fill`, counted as 1 above full.
static func _fill_sum(fill: float) -> float:
	return fill * fill / 2.0 if fill <= 1.0 else fill - 0.5
