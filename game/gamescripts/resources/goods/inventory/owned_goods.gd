## What one owner has of a good in a storage, and what they paid for it. Kept by GoodsOwners, one per good and owner: two
## shops at one station share the storage, but not the goods.
@icon("res://assets/icons/inventory/owned_goods.svg")
class_name OwnedGoods extends Resource

## Null only in GoodsOwners.parts_for_use(): goods that belong to those who make them here.
@export_storage var owner: OwnerData
## In units.
@export_storage var amount: float = 0.0
## For all of them together, in DM, with the rent for the truck if the owner had them fetched. Goods bought at different prices are mixed, so each unit cost the average.
@export_storage var paid: float = 0.0


static func of(_owner: OwnerData, _amount: float, _paid: float = 0.0) -> OwnedGoods:
	var made := OwnedGoods.new()
	made.owner = _owner
	made.amount = _amount
	made.paid = _paid
	return made


## A copy with the same owner, for putting things back later. duplicate() could copy the owner along.
func copy() -> OwnedGoods:
	return of(owner, amount, paid)


## Take out the part `share` (0 to 1), and the same part of what it cost.
func shrink(share: float) -> void:
	amount -= amount * share
	paid -= paid * share
