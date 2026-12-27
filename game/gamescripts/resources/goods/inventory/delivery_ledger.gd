## The company's delivery bookkeeping on one inventory, apart from the stock itself:
## - sold: cargo an industry here has bought, paid on unloading, with its owner and what it cost (SoldGoods). No
##   vehicle can load it again, so nothing is sold twice.
## - delivered: cargo the company put down here without selling it: nobody needs it, or it came from here. It is still
##   the company's and can be loaded again for nothing. Should an industry here use it after all, it pays then
##   (IndustryProduction). Cargo on carriers is always the company's and needs no mark.
## - origins: for carriers (vehicles, the player's bag), where their cargo was loaded (CargoOrigins),
##   so cargo put back where it came from isn't paid as a delivery (InventoryTransferService).
##
## Split out of GoodsInventory on 2026-12-01 (inventory cleanup step 3). Who counts as a carrier or a
## receiver is InventoryRoles' business, not this ledger's.
class_name DeliveryLedger extends Resource

## Less than this is nothing: a rest from rounding.
const NOTHING: float = 0.00001

## Good → what the industries here have bought of it: an Array[SoldGoods], one per owner.
@export_storage var sold: Dictionary[StringName, Array] = {}
## Good → amount unloaded here that is still the company's.
@export_storage var delivered: Dictionary[StringName, float] = {}
## Where a carrier's cargo was loaded. Runtime only.
var origins := CargoOrigins.new()


func _init() -> void:
	resource_local_to_scene = true


## How much of `key` here the industries have bought, all owners together.
func sold_amount(key: StringName) -> float:
	var total: float = 0.0
	for goods: SoldGoods in sold.get(key, []):
		total += goods.amount
	return total


## What `owner` has bought of `key` here, or null.
func sold_to(key: StringName, owner: OwnerData) -> SoldGoods:
	for goods: SoldGoods in sold.get(key, []):
		if goods.owner == owner:
			return goods
	return null


## `owner` bought `amount` more of `key` for `paid` DM.
func mark_sold(key: StringName, amount: float, owner: OwnerData, paid: float) -> void:
	if amount <= 0.0:
		return
	var goods: SoldGoods = sold_to(key, owner)
	if goods == null:
		goods = SoldGoods.of(owner, 0.0, 0.0)
		if not sold.has(key):
			sold[key] = []
		sold[key].append(goods)
	goods.amount += amount
	goods.paid += paid


## A copy of what is sold of `key`, for restore_sold().
func sold_copy(key: StringName) -> Array[SoldGoods]:
	var copies: Array[SoldGoods] = []
	for goods: SoldGoods in sold.get(key, []):
		copies.append(goods.copy())
	return copies


## Put what is sold of `key` back to what sold_copy() gave before.
func restore_sold(key: StringName, before: Array[SoldGoods]) -> void:
	if before.is_empty():
		sold.erase(key)
	else:
		sold[key] = before


## How much of `key` here was delivered and is still the company's.
func delivered_amount(key: StringName) -> float:
	return delivered.get(key, 0.0)


## `amount` more of `key` was delivered here.
func mark_delivered(key: StringName, amount: float) -> void:
	if amount > 0.0:
		delivered[key] = delivered_amount(key) + amount


## Put the delivered amount of `key` back to `amount` (undoing a transfer that failed halfway).
func restore_delivered(key: StringName, amount: float) -> void:
	if amount > 0.0:
		delivered[key] = amount
	else:
		delivered.erase(key)


## `amount` of `key` left the stock: the marks shrink with it. An industry uses up what it has bought first, then what
## the company has left here, and last what has no mark. Vehicles can't load what is sold, so whoever loads corrects
## the marks afterwards (on_loaded()). Of the sold goods, every owner loses the same part.
func on_removed(key: StringName, amount: float) -> void:
	var in_all: float = sold_amount(key)
	var of_sold: float = minf(amount, in_all)
	if of_sold > 0.0:
		if in_all - of_sold <= NOTHING:
			sold.erase(key)
		else:
			for goods: SoldGoods in sold[key]:
				goods.shrink(of_sold / in_all)
	if delivered.has(key):
		restore_delivered(key, delivered[key] - (amount - of_sold))


## A vehicle has loaded `amount` of `key`: that took none of the sold goods. `sold_before` and `delivered_before` are the
## marks before the loading.
func on_loaded(key: StringName, amount: float, sold_before: Array[SoldGoods], delivered_before: float) -> void:
	restore_sold(key, sold_before)
	restore_delivered(key, delivered_before - amount)


## Add `other`'s marks and origins to these (joining trains, see GoodsInventory.absorb_stock()).
func merge(other: DeliveryLedger) -> void:
	for key: StringName in other.delivered:
		delivered[key] = delivered_amount(key) + other.delivered[key]
	for key: StringName in other.sold:
		for goods: SoldGoods in other.sold[key]:
			mark_sold(key, goods.amount, goods.owner, goods.paid)
	origins.merge(other.origins)
