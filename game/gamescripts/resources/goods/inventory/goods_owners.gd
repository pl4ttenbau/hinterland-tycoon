## Whose the cargo in one storage is. Every GoodsInventory has one of these, next to its PassengerGroups.
##
## - An industry owns what it has bought. No vehicle can load that, so nothing is sold twice.
## - The company owns what it put down here without selling it: nobody needs it, or it came from here. It can load that
##   again for nothing.
## - What has no owner in here belongs to those who make it at this station. It isn't noted, as they may be several.
##
## Cargo on a vehicle or in the player's bag isn't noted either: it belongs to whoever the vehicle belongs to.
##
## Only GoodsInventory.change_stack() changes this, together with the stock. It is told whose goods come or go. Who buys
## and pays is up to GoodsTrade.
@icon("res://assets/icons/inventory/goods_owners.svg")
class_name GoodsOwners extends Resource

## Less than this is nothing: a rest from rounding.
const NOTHING: float = 0.00001

## Good → an Array[OwnedGoods], one per owner.
@export_storage var by_good: Dictionary[StringName, Array] = {}


func _init() -> void:
	resource_local_to_scene = true


#region Asking
## What `owner` has of `key` here, or null.
func goods_of(key: StringName, owner: OwnerData) -> OwnedGoods:
	for goods: OwnedGoods in by_good.get(key, []):
		if goods.owner == owner:
			return goods
	return null


## How much of `key` here is `owner`'s, in units.
func amount_of(key: StringName, owner: OwnerData) -> float:
	var goods: OwnedGoods = goods_of(key, owner)
	return goods.amount if goods != null else 0.0


## How much of `key` here has an owner, all of them together.
func total(key: StringName) -> float:
	var sum: float = 0.0
	for goods: OwnedGoods in by_good.get(key, []):
		sum += goods.amount
	return sum


## How much of `key` other industries than `owner` have bought.
func bought_by_others(key: StringName, owner: OwnerData) -> float:
	var sum: float = 0.0
	for goods: OwnedGoods in by_good.get(key, []):
		if _is_others(goods, owner):
			sum += goods.amount
	return sum


## Whose goods an industry uses up when it takes `amount` of `key`: first its own (`user`), then what other industries
## bought, then the company's, and last what belongs to the makers here (a part with the owner null). Each part comes with
## what its owner paid for it. `leave_others`: don't touch what other industries bought; shops sell only their own.
func parts_for_use(key: StringName, amount: float, user: OwnerData, company: OwnerData, leave_others: bool = false) -> Array[OwnedGoods]:
	var order: Array[OwnedGoods] = []
	order.assign(by_good.get(key, []))
	var rank := func(goods: OwnedGoods) -> int:
		if goods.owner == user:
			return 0
		return 2 if goods.owner == company else 1
	order.sort_custom(func(a: OwnedGoods, b: OwnedGoods) -> bool: return rank.call(a) < rank.call(b))
	var parts: Array[OwnedGoods] = []
	var left: float = amount
	for goods: OwnedGoods in order:
		if leave_others and _is_others(goods, user):
			continue
		var part: float = minf(left, goods.amount)
		if part > NOTHING:
			parts.append(OwnedGoods.of(goods.owner, part, goods.paid * part / goods.amount))
			left -= part
	if left > 0.0:
		parts.append(OwnedGoods.of(null, left))
	return parts


## Bought by an industry other than `owner`. The company's goods are for whoever needs them, so they don't count.
static func _is_others(goods: OwnedGoods, owner: OwnerData) -> bool:
	return goods.owner != owner and not goods.owner.is_player()
#endregion


#region Changing, only for GoodsInventory and GoodsTransaction
## `amount` more of `key` is `owner`'s, who paid `paid` DM for it.
func add(key: StringName, amount: float, owner: OwnerData, paid: float = 0.0) -> void:
	if owner == null or amount <= 0.0:
		return
	var goods: OwnedGoods = goods_of(key, owner)
	if goods == null:
		goods = OwnedGoods.of(owner, 0.0)
		if not by_good.has(key):
			by_good[key] = []
		by_good[key].append(goods)
	goods.amount += amount
	goods.paid += paid


## `amount` of `key` that is `owner`'s left the storage.
func take(key: StringName, amount: float, owner: OwnerData) -> void:
	var goods: OwnedGoods = goods_of(key, owner)
	if goods == null:
		return
	if goods.amount - amount <= NOTHING:
		by_good[key].erase(goods)
		if by_good[key].is_empty():
			by_good.erase(key)
	else:
		goods.shrink(amount / goods.amount)


## `amount` of `key` left the storage and nobody said whose it was: first the `unowned` part, then the same share from
## everyone.
func take_any(key: StringName, amount: float, unowned: float) -> void:
	var in_all: float = total(key)
	var owned: float = amount - unowned
	if in_all <= 0.0 or owned <= NOTHING:
		return
	if in_all - owned <= NOTHING:
		by_good.erase(key)
		return
	for goods: OwnedGoods in by_good[key]:
		goods.shrink(owned / in_all)


## A copy of who has what of `key`, for restore().
func copy_of(key: StringName) -> Array[OwnedGoods]:
	var copies: Array[OwnedGoods] = []
	for goods: OwnedGoods in by_good.get(key, []):
		copies.append(goods.copy())
	return copies


## Put the owners of `key` back to what copy_of() gave before.
func restore(key: StringName, before: Array[OwnedGoods]) -> void:
	if before.is_empty():
		by_good.erase(key)
	else:
		by_good[key] = before


## Add `other`'s goods to these (joining trains, see GoodsInventory.absorb_stock()).
func merge(other: GoodsOwners) -> void:
	for key: StringName in other.by_good:
		for goods: OwnedGoods in other.by_good[key]:
			add(key, goods.amount, goods.owner, goods.paid)
#endregion
