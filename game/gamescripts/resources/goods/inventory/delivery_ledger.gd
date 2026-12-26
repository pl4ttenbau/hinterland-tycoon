## The company's delivery bookkeeping on one inventory, apart from the stock itself:
## - sold: cargo an industry here has bought from the company, paid on unloading. It belongs to the buyer: no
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

## Good → amount an industry here has bought.
@export_storage var sold: Dictionary[StringName, float] = {}
## Good → amount unloaded here that is still the company's.
@export_storage var delivered: Dictionary[StringName, float] = {}
## Where a carrier's cargo was loaded. Runtime only.
var origins := CargoOrigins.new()


func _init() -> void:
	resource_local_to_scene = true


## How much of `key` here an industry has bought.
func sold_amount(key: StringName) -> float:
	return sold.get(key, 0.0)


## An industry here bought `amount` more of `key`.
func mark_sold(key: StringName, amount: float) -> void:
	if amount > 0.0:
		sold[key] = sold_amount(key) + amount


## Set the sold amount of `key` back to `amount`.
func restore_sold(key: StringName, amount: float) -> void:
	if amount > 0.0:
		sold[key] = amount
	else:
		sold.erase(key)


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
## the marks afterwards (on_loaded()).
func on_removed(key: StringName, amount: float) -> void:
	var of_sold: float = minf(amount, sold_amount(key))
	if of_sold > 0.0:
		restore_sold(key, sold_amount(key) - of_sold)
	if delivered.has(key):
		restore_delivered(key, delivered[key] - (amount - of_sold))


## A vehicle has loaded `amount` of `key`: that took none of the sold goods. `sold_before` and `delivered_before` are the
## marks before the loading.
func on_loaded(key: StringName, amount: float, sold_before: float, delivered_before: float) -> void:
	restore_sold(key, sold_before)
	restore_delivered(key, delivered_before - amount)


## Add `other`'s marks and origins to these (joining trains, see GoodsInventory.absorb_stock()).
func merge(other: DeliveryLedger) -> void:
	for key: StringName in other.delivered:
		delivered[key] = delivered_amount(key) + other.delivered[key]
	for key: StringName in other.sold:
		mark_sold(key, other.sold[key])
	origins.merge(other.origins)
