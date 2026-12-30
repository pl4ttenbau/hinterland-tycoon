## Finds everything that gets an icon on the minimap: stations, town centres, industries and depots. Only reads what the
## map's loaders have; MinimapIcons does the drawing.
##
## A new kind of icon is a new function here, added to all().
class_name MinimapPlaces extends RefCounted

const STATION: Texture2D = preload("res://assets/icons/minimap/station.svg")
const TOWN: Texture2D = preload("res://assets/icons/minimap/town_center.svg")
const INDUSTRY: Texture2D = preload("res://assets/icons/minimap/industry.svg")
const RAIL_DEPOT: Texture2D = preload("res://assets/icons/minimap/rail_depot.svg")
const ROAD_DEPOT: Texture2D = preload("res://assets/icons/minimap/road_depot.svg")


## Every place of the running map. Later ones are drawn over earlier ones, so stations, which the player looks for most,
## come last.
static func all() -> Array[MinimapPlace]:
	var places: Array[MinimapPlace] = []
	if is_instance_valid(Managers.towns):
		places.append_array(towns(Managers.towns.storage.get_centers()))
	if is_instance_valid(Managers.industries):
		places.append_array(industries(Managers.industries.storage.get_all()))
	if is_instance_valid(Managers.depots):
		places.append_array(views(Managers.depots.road_containers, ROAD_DEPOT))
		places.append_array(views(Managers.depots.rail_containers, RAIL_DEPOT))
		# There is no tram icon; a tram depot is a house with tracks as well.
		places.append_array(views(Managers.depots.tram_containers, RAIL_DEPOT))
	if is_instance_valid(Managers.interchanges):
		places.append_array(stations(Managers.interchanges.interchanges))
	return places


## With their names. The placed centres and not TownData.pos_xz, because a centre can have been moved on the map.
static func towns(centres: Array[Town3D]) -> Array[MinimapPlace]:
	var places: Array[MinimapPlace] = []
	for centre: Variant in centres:
		if is_instance_valid(centre) and (centre as Town3D).is_inside_tree() and (centre as Town3D).town != null:
			places.append(MinimapPlace.of(TOWN, (centre as Town3D).global_position, (centre as Town3D).town.town_name))
	return places


static func industries(sites: Array[IndustryData]) -> Array[MinimapPlace]:
	var places: Array[MinimapPlace] = []
	for site: IndustryData in sites:
		if site != null:
			places.append(MinimapPlace.of(INDUSTRY, site.pos))
	return places


## One icon per station, in the middle of its stops: a bus stop with a shelter on each side of the road is one station.
static func stations(interchanges: Array[InterchangeData]) -> Array[MinimapPlace]:
	var places: Array[MinimapPlace] = []
	for interchange: InterchangeData in interchanges:
		var middle: Vector3 = PassengerFares.position_of(interchange)
		if middle.is_finite():
			places.append(MinimapPlace.of(STATION, middle))
	return places


## Places of things that stand in the world as nodes. `nodes` has no element type, so that arrays of any Node3D class fit.
static func views(nodes: Array, icon: Texture2D) -> Array[MinimapPlace]:
	var places: Array[MinimapPlace] = []
	for node: Variant in nodes:
		if is_instance_valid(node) and (node as Node3D).is_inside_tree():
			places.append(MinimapPlace.of(icon, (node as Node3D).global_position))
	return places
