## Credits delivered cargo to the industries that made it (IndustryData.transported_total), so the Industries tab
## can show how much of its production each one gets rid of. And pays them for what is loaded (IndustryData.wealth).
##
## A vehicle remembers the storage its cargo was loaded from (CargoOrigins), not the industry: several industries
## at one station share that storage. So the cargo is credited to those of them that make the good, in
## proportion to what they have made.
@icon("res://assets/icons/inventory/transport_credit.svg")
class_name TransportCredit extends RefCounted


## A company vehicle delivered cargo `key`; `parts` says how much came from which storage (instance id →
## amount, from CargoOrigins). What came from `target_id`, the storage it was unloaded into, was only put back.
static func credit(key: StringName, parts: Dictionary, target_id: int) -> void:
	for origin: int in parts:
		if origin == target_id:
			continue
		var makers: Array[IndustryData] = makers_at(origin, key)
		var made: float = 0.0
		for maker: IndustryData in makers:
			made += maker.produced_total
		if made <= 0.0:
			continue
		for maker: IndustryData in makers:
			maker.record_transport(float(parts[origin]) * maker.produced_total / made)


## Someone bought `key` out of the storage `storage_id` for `price` DM, the company or a neighbour that uses it: those who make it there share the money in
## proportion to what they have made.
static func pay_makers(storage_id: int, key: StringName, price: float) -> void:
	var makers: Array[IndustryData] = makers_at(storage_id, key)
	var made: float = 0.0
	for maker: IndustryData in makers:
		made += maker.produced_total
	for maker: IndustryData in makers:
		# The stock may be from before anyone counted; then all get the same.
		maker.as_owner.earn(price * (maker.produced_total / made if made > 0.0 else 1.0 / makers.size()))


## A vehicle or the player took cargo `key` out of the storage `storage_id`: those who make it there have been served, so
## their waiting begins anew (GoodsWaiting).
static func note_fetched(storage_id: int, key: StringName) -> void:
	for maker: IndustryData in makers_at(storage_id, key):
		maker.waiting.fetched(key, GoodsWaiting.now_minutes())


## The industries that make `key` and put it into the storage with this instance id.
static func makers_at(storage_id: int, key: StringName) -> Array[IndustryData]:
	var makers: Array[IndustryData] = []
	for industry: IndustryData in industries_at(storage_id):
		if industry.ind_type.produces.any(func(item: RecipeItem) -> bool: return StringName(item.good) == key):
			makers.append(industry)
	return makers


## All industries that use the storage with this instance id.
static func industries_at(storage_id: int) -> Array[IndustryData]:
	var found: Array[IndustryData] = []
	if not is_instance_valid(Managers.industries):
		return found
	for view: Industry3D in Managers.industries.storage.get_containers():
		if not is_instance_valid(view) or view.industry == null or view.industry.ind_type == null:
			continue
		var storage: GoodsInventory = view.get_inventory()
		if storage == null or storage.get_instance_id() != storage_id:
			continue
		found.append(view.industry)
	return found
