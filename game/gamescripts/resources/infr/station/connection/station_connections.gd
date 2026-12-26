## Building membership belongs to an interchange; standalone stations remain
## supported for legacy callers until connection Resources become packed IDs.
class_name StationConnections extends Resource

## Held weakly: the parent station or interchange owns these connections.
var parent: GameEntityData:
	set(value): _parent = weakref(value) if value != null else null
	get(): return _parent.get_ref() if _parent != null else null
var _parent: WeakRef = null

@export_storage var industries: Array[StationIndustryConnection] = []
@export_storage var houses: Array[StationResidentialConnection] = []

signal new_connection(is_industry: bool)
## An industry was connected or disconnected. The interchange shares its room by what they need.
signal industries_changed()

func _init(_parent: GameEntityData = null) -> void:
	self.parent = _parent

## How many people live in the connected homes: everyone who can start or end a trip here.
func residents() -> int:
	var count: int = 0
	for connection: StationResidentialConnection in houses:
		if is_instance_valid(connection.house) and connection.house.res_bld_obj != null:
			count += connection.house.res_bld_obj.population()
	return count

#region Add Connection
func connect_house(house: Residence3D, reachable: Array[AbstractStation] = []):
	for existing: StationResidentialConnection in houses:
		if existing.house == house:
			return
	self.houses.append(StationResidentialConnection.new(self.parent, house, reachable))
	self.new_connection.emit(false)

func connect_industry(industry: IndustryData, reachable: Array[AbstractStation] = []):
	for existing: StationIndustryConnection in industries:
		if existing.industry == industry:
			industry.station_connection = existing
			return
	var ind_connection := StationIndustryConnection.new(self.parent, industry, reachable)
	self.industries.append(ind_connection)
	industry.station_connection = ind_connection
	self.new_connection.emit(true)
	self.industries_changed.emit()

func disconnect_industry(connection: StationIndustryConnection) -> void:
	industries.erase(connection)
	if connection.industry != null and connection.industry.station_connection == connection:
		connection.industry.station_connection = null
	industries_changed.emit()

func clear_houses() -> void:
	for connection: StationResidentialConnection in houses:
		if is_instance_valid(connection.house) and connection.house.res_bld_obj != null:
			var data: ResidenceBuildingData = connection.house.res_bld_obj
			if data.connected_interchange == connection.interchange:
				data.connected_interchange = null
				data.reachable_stops.clear()
	houses.clear()

func clear_industries() -> void:
	for connection: StationIndustryConnection in industries:
		if connection.industry != null and connection.industry.station_connection == connection:
			connection.industry.station_connection = null
	industries.clear()
	industries_changed.emit()
#endregion

#region Shared room
## The cargo that gets a share when the station shares its room: all that its industries use, plus what those make that
## turn little into more (a fishery: 3 units in, 5 out). Without a share, a storage full of inputs would leave no room
## for the fish and stop the fishery for good. Others free enough room with every batch.
func goods_to_share() -> Array[StringName]:
	var found: Array[StringName] = []
	for connection: StationIndustryConnection in industries:
		var type: IndustryType = _type_of(connection)
		if type == null:
			continue
		_add_cargo(type.requires, found)
		var used: float = _required_cargo(type)
		if used > 0.0 and _sum(type.produces) > used:
			_add_cargo(type.produces, found)
	return found

## Whether shops are the only ones here that depend on deliveries. A mine that could use tools doesn't count.
func supplies_only_shops() -> bool:
	var has_shop: bool = false
	for connection: StationIndustryConnection in industries:
		var type: IndustryType = _type_of(connection)
		if type == null:
			continue
		if type.is_shop():
			has_shop = true
		elif _required_cargo(type) > 0.0:
			return false
	return has_shop

static func _type_of(connection: StationIndustryConnection) -> IndustryType:
	return connection.industry.ind_type if connection != null and connection.industry != null else null

## What one batch needs, without the optional goods.
static func _required_cargo(type: IndustryType) -> float:
	return _sum(type.requires.filter(func(row: TransformedGood) -> bool: return not row.is_boost()))

static func _sum(rows: Array[TransformedGood]) -> float:
	var total: float = 0.0
	for row: TransformedGood in rows:
		if _is_cargo(row):
			total += row.res_modifier
	return total

static func _add_cargo(rows: Array[TransformedGood], found: Array[StringName]) -> void:
	for row: TransformedGood in rows:
		if _is_cargo(row) and not found.has(StringName(row.res_key)):
			found.append(StringName(row.res_key))

static func _is_cargo(row: TransformedGood) -> bool:
	var good: BaseGoodsType = GameTypes.resource_types.get(StringName(row.res_key))
	return good != null and not good.is_passenger() and row.res_modifier > 0.0
#endregion
