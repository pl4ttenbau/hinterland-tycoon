## The company's delivery bookkeeping on one inventory, apart from the stock itself:
## - delivered: cargo the company unloaded here that waits for a consumer; an industry using it pays
##   for it (IndustryProduction). Unloaded stock is marked here, used or moved stock unmarked.
## - origins: for carriers (vehicles, the player's bag), where their cargo was loaded (CargoOrigins),
##   so cargo put back where it came from isn't paid as a delivery (InventoryTransferService).
##
## Split out of GoodsInventory on 2026-12-01 (inventory cleanup step 3). Who counts as a carrier or a
## receiver is InventoryRoles' business, not this ledger's.
class_name DeliveryLedger extends Resource

## Good → delivered amount still waiting for a consumer.
@export_storage var delivered: Dictionary[StringName, float] = {}
## Where a carrier's cargo was loaded. Runtime only.
var origins := CargoOrigins.new()


func _init() -> void:
	resource_local_to_scene = true


## How much of `key` here was delivered and still waits for a consumer.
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


## `amount` of `key` left the stock (used, moved on): the delivered mark shrinks with it, first.
## Delivered cargo is assumed to go first, so a consumer pays as soon as delivered stock is there.
func on_removed(key: StringName, amount: float) -> void:
	if not delivered.has(key):
		return
	var remaining: float = delivered[key] - amount
	if remaining > 0.0:
		delivered[key] = remaining
	else:
		delivered.erase(key)


## Add `other`'s marks and origins to these (joining trains, see GoodsInventory.absorb_stock()).
func merge(other: DeliveryLedger) -> void:
	for key: StringName in other.delivered:
		delivered[key] = delivered_amount(key) + other.delivered[key]
	origins.merge(other.origins)
