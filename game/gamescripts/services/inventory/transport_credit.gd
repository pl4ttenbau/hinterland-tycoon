## Credits delivered cargo to the industries that made it (IndustryData.transported_total), so the Industries tab
## can show how much of its production each one gets rid of, and pays them for it (IndustryData.wealth).
##
## A vehicle remembers the storage its cargo was loaded from (CargoOrigins), not the industry: several industries
## at one station share that storage. So the cargo is credited to those of them that make the good, in
## proportion to what they have made.
class_name TransportCredit extends RefCounted


## A company vehicle delivered cargo `key`; `parts` says how much came from which storage (instance id →
## amount, from CargoOrigins). What came from `target_id`, the storage it was unloaded into, was only put back.
## `target_pos` is where it was unloaded, for its price (CargoValue); Vector3.INF when unknown.
static func credit(key: StringName, parts: Dictionary, target_id: int, target_pos: Vector3 = Vector3.INF) -> void:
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
			# Paid only for what counted, so goods that others made and this station passed on earn nothing extra.
			var counted: float = maker.record_transport(float(parts[origin]) * maker.produced_total / made)
			maker.as_owner.earn(CargoValue.of(key, counted, maker.pos, target_pos))


## A vehicle or the player took cargo `key` out of the storage `storage_id`: those who make it there have been served, so
## their waiting begins anew (GoodsWaiting).
static func note_fetched(storage_id: int, key: StringName) -> void:
	for maker: IndustryData in makers_at(storage_id, key):
		maker.waiting.fetched(key, GoodsWaiting.now_minutes())


## The industries that make `key` and put it into the storage with this instance id.
static func makers_at(storage_id: int, key: StringName) -> Array[IndustryData]:
	var makers: Array[IndustryData] = []
	for industry: IndustryData in industries_at(storage_id):
		if industry.ind_type.produces.any(func(good: TransformedGood) -> bool: return StringName(good.res_key) == key):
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
