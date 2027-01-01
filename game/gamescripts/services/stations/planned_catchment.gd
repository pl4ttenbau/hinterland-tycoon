## What a planned stop would bring its station: the homes and industries it reaches. Worked out with the same rules as for
## finished stops (StationReach), so what is shown before building is what the station gets.
##
## A building belongs to one station only, the one with the nearest stop. Those within reach that stay with another station
## are listed separately, in `taken`: a stop there brings nothing for them.
class_name PlannedCatchment extends RefCounted

var homes: Array[Node3D] = []
var industries: Array[Node3D] = []
var taken: Array[Node3D] = []


## What a stop of kind `station_type` at `placement` (StationCreator.placement_on()) gets among all buildings of the map.
## `joined`: the station it becomes part of, null for a new one.
static func of(placement: Dictionary, station_type: String, joined: InterchangeData) -> PlannedCatchment:
	var result := PlannedCatchment.new()
	if not is_instance_valid(Managers.interchanges):
		return result
	var stations: Array[InterchangeData] = Managers.interchanges.interchanges
	var position: Vector3 = placement.position
	var houses: Array[Residence3D] = []
	for town: TownData in GlobalState.towns:
		houses.append_array(town.res_bld_containers)
	var rail: bool = placement.domain == EnumInfrDomain.RAIL
	result.add_homes(houses, position, StationReach.of_kind(rail, station_type, joined, false), joined, stations)
	result.add_industries(GlobalState.ind_bld_containers, position, StationReach.of_kind(rail, station_type, joined, true), joined, stations)
	return result


func add_homes(houses: Array[Residence3D], stop: Vector3, reach: float, joined: InterchangeData, stations: Array[InterchangeData]) -> void:
	for house: Residence3D in houses:
		# Houses without data are not connected to stations either.
		if is_instance_valid(house) and house.res_bld_obj != null:
			_add(house, house.global_position, homes, stop, reach, joined, stations, false)


func add_industries(buildings: Array[Industry3D], stop: Vector3, reach: float, joined: InterchangeData, stations: Array[InterchangeData]) -> void:
	for building: Industry3D in buildings:
		if is_instance_valid(building) and building.industry != null:
			_add(building, building.industry.pos, industries, stop, reach, joined, stations, true)


func _add(building: Node3D, place: Vector3, served: Array[Node3D], stop: Vector3, reach: float,
		joined: InterchangeData, stations: Array[InterchangeData], cargo: bool) -> void:
	var distance: float = place.distance_squared_to(stop)
	if distance > reach ** 2:
		return
	var rivals: Array[AbstractStation] = StationReach.stops_for(stations, place, cargo)
	# At equal distance the older station keeps it, as in StationReach.stops_for().
	if rivals.is_empty() or rivals[0].interchange == joined or distance < place.distance_squared_to(rivals[0].position):
		served.append(building)
	else:
		taken.append(building)


## "Reaches 14 homes, 1 industry", and how many of those in reach stay with another station.
func describe() -> String:
	var text: String = "Reaches %s, %s" % [_count(homes.size(), "home", "homes"), _count(industries.size(), "industry", "industries")]
	return text if taken.is_empty() else "%s · %d more belong to a closer station" % [text, taken.size()]


static func _count(amount: int, one: String, many: String) -> String:
	return "%d %s" % [amount, one if amount == 1 else many]
