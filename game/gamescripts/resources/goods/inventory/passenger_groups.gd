## Where the passengers in an inventory are going: good (passenger, tourist, …) → destination
## interchange → count. Passengers bound for different interchanges never merge into one stock row,
## so a bus picks up exactly the people its route brings closer to their goal.
##
## The rest of the passengers in the stock have no destination yet (GoodsInventory.stack_amount() with
## -1): the stock minus assigned_total().
##
## Also upgrades old saves: before interchanges, destinations were stop numbers (legacy_by_stop). They
## are translated through the stop catalog once it is loaded (upgrade_legacy()); people whose old stop
## is gone stay in the stock as unassigned. Split out of GoodsInventory on 2026-12-01 (cleanup step 3).
@icon("res://assets/icons/inventory/passenger_groups.svg")
class_name PassengerGroups extends Resource

## Passenger good → destination interchange number → count.
@export var by_interchange: Dictionary = {}
## Old saves: passenger good → destination stop number → count, until upgrade_legacy() converts them.
@export var legacy_by_stop: Dictionary = {}


func _init() -> void:
	resource_local_to_scene = true


## How many of `key` are bound for interchange `destination`.
func amount(key: StringName, destination: int) -> float:
	upgrade_legacy()
	return float(by_interchange.get(key, {}).get(destination, 0.0))


## How many of `key` have some destination (old stop-number groups included, while not upgraded).
func assigned_total(key: StringName) -> float:
	upgrade_legacy()
	var total: float = 0.0
	for count: float in by_interchange.get(key, {}).values():
		total += count
	for count: float in legacy_by_stop.get(key, {}).values():
		total += count
	return total


## Destination interchange → count for `key`, as a copy.
func destinations(key: StringName) -> Dictionary:
	upgrade_legacy()
	return by_interchange.get(key, {}).duplicate()


## Change the group of `key` bound for `destination` by `delta`; an emptied group goes. The caller
## (GoodsInventory.change_stack()) has checked the stock.
func change(key: StringName, destination: int, delta: float) -> void:
	upgrade_legacy()
	var groups: Dictionary = by_interchange.get(key, {}).duplicate()
	groups[destination] = float(groups.get(destination, 0.0)) + delta
	if is_zero_approx(groups[destination]):
		groups.erase(destination)
	by_interchange[key] = groups


## Add `other`'s groups to these (joining trains, see GoodsInventory.absorb_stock()).
func merge(other: PassengerGroups) -> void:
	PassengerGroups._merge_into(by_interchange, other.by_interchange)
	PassengerGroups._merge_into(legacy_by_stop, other.legacy_by_stop)


## Translate old stop-number groups into interchange groups once the stop catalog is loaded; stops
## of one interchange merge. Does nothing until then, or when there is nothing to upgrade.
func upgrade_legacy() -> void:
	if legacy_by_stop.is_empty() or not is_instance_valid(Managers.interchanges):
		return
	var catalog: InterchangesLoader = Managers.interchanges
	if not catalog.is_loaded or catalog.stops_by_num.size() < catalog.stop_definitions.size():
		return
	var old: Dictionary = legacy_by_stop
	# Cleared first: change()/amount() below call back into here.
	legacy_by_stop = {}
	for key: StringName in old:
		var groups: Dictionary = by_interchange.get(key, {}).duplicate()
		for stop_id: int in old[key]:
			var stop: AbstractStation = catalog.stops_by_num.get(stop_id)
			if stop == null or stop.interchange == null:
				continue
			var destination: int = stop.interchange.num
			groups[destination] = float(groups.get(destination, 0.0)) + float(old[key][stop_id])
		by_interchange[key] = groups


static func _merge_into(target: Dictionary, source: Dictionary) -> void:
	for key: StringName in source:
		var groups: Dictionary = target.get(key, {})
		for destination: int in source[key]:
			groups[destination] = float(groups.get(destination, 0.0)) + float(source[key][destination])
		target[key] = groups
