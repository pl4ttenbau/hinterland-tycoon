## Where the passengers in an inventory are going: good (passenger, tourist, …) → destination
## interchange → count. Passengers bound for different interchanges never merge into one stock row,
## so a bus picks up exactly the people its route brings closer to their goal.
##
## The rest of the passengers in the stock have no destination yet (GoodsInventory.stack_amount() with
## -1): the stock minus assigned_total().
##
## Split out of GoodsInventory on 2026-12-01 (cleanup step 3).
@icon("res://assets/icons/inventory/passenger_groups.svg")
class_name PassengerGroups extends Resource

## Passenger good → destination interchange number → count.
@export var by_interchange: Dictionary = {}


func _init() -> void:
	resource_local_to_scene = true


## How many of `key` are bound for interchange `destination`.
func amount(key: StringName, destination: int) -> float:
	return float(by_interchange.get(key, {}).get(destination, 0.0))


## How many of `key` have some destination.
func assigned_total(key: StringName) -> float:
	var total: float = 0.0
	for count: float in by_interchange.get(key, {}).values():
		total += count
	return total


## Destination interchange → count for `key`, as a copy.
func destinations(key: StringName) -> Dictionary:
	return by_interchange.get(key, {}).duplicate()


## Change the group of `key` bound for `destination` by `delta`; an emptied group goes. The caller
## (GoodsInventory.change_stack()) has checked the stock.
func change(key: StringName, destination: int, delta: float) -> void:
	var groups: Dictionary = by_interchange.get(key, {}).duplicate()
	groups[destination] = float(groups.get(destination, 0.0)) + delta
	if is_zero_approx(groups[destination]):
		groups.erase(destination)
	by_interchange[key] = groups


## Add `other`'s groups to these (joining trains, see GoodsInventory.absorb_stock()).
func merge(other: PassengerGroups) -> void:
	PassengerGroups._merge_into(by_interchange, other.by_interchange)


static func _merge_into(target: Dictionary, source: Dictionary) -> void:
	for key: StringName in source:
		var groups: Dictionary = target.get(key, {})
		for destination: int in source[key]:
			groups[destination] = float(groups.get(destination, 0.0)) + float(source[key][destination])
		target[key] = groups
