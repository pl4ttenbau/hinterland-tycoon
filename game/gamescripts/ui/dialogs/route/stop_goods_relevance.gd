## Which goods the stop service dialog lists first, under "For this stop", before the collapsed
## "Other goods". The interchange decides, as it holds the storage and the industry connections:
## - what its industries take in (StopServiceRules.wanted_goods()) and produce (produced_goods());
## - what its storage holds right now (cargo and passengers);
## - what Auto would do here, and what the point's own actions already name, so a saved setup or
##   the guess is never hidden under "Other goods".
## Passenger kinds always count: every interchange has travellers.
##
## A stop without an interchange has no storage and only its own connections. (Stops shouldn't exist
## without one; that is for the data model to ensure, not this list.)
##
## Read only and free of layout: the dialog asks, the StopGoodsTable places the rows.
class_name StopGoodsRelevance extends RefCounted


## The relevant goods for point `point` at `stop`, with `auto` the Auto guess for it; sorted.
static func relevant(stop: AbstractStation, point: RoutePoint, auto: StopServiceRules.Service,
		catalog: Dictionary = GameTypes.resource_types) -> Array[StringName]:
	var found: Array[StringName] = []
	_add(found, StopServiceRules.wanted_goods(stop, catalog))
	_add(found, StopServiceRules.produced_goods(stop, catalog))
	_add(found, stocked_goods(stop))
	if auto != null:
		_add_actions(found, auto.actions)
	if point != null:
		_add_actions(found, point.actions)
	for key: Variant in catalog:
		var good: BaseGoodsType = catalog[key]
		if good != null and good.is_passenger():
			_add(found, [key])
	found.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return found


## The goods the interchange of `stop` has in storage now, cargo and passengers; none without one.
static func stocked_goods(stop: AbstractStation) -> Array[StringName]:
	var found: Array[StringName] = []
	var inventory: GoodsInventory = stop.get_interchange_inventory() if stop != null else null
	if inventory == null:
		return found
	for of_passengers: bool in [false, true]:
		for stack: InventoryStack in inventory.stacks(of_passengers):
			if stack.amount > 0.0 and not found.has(stack.good_key):
				found.append(stack.good_key)
	return found


static func _add(found: Array[StringName], keys: Array) -> void:
	for key: Variant in keys:
		var good_key := StringName(key)
		if not found.has(good_key):
			found.append(good_key)


static func _add_actions(found: Array[StringName], actions: Array[RouteAction]) -> void:
	for action: RouteAction in actions:
		if action != null:
			_add(found, action.goods)
