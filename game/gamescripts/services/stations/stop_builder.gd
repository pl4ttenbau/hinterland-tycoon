## Builds a stop (a bus stop or a rail platform) during play: checks the place, charges the company, and either adds the
## stop to a station nearby or opens a new station for it. The counterpart of StopEraser.
##
## Where the stop goes is a `placement`, as captured by StationCreator.placement_on(): domain (EnumInfrDomain.ROAD or
## RAIL), infrastructure_num, offset, node_index, origin (where the player stands), position, and for platforms
## platform_side and hide_platform. StationCreator and its dialog do the choosing, this class the building.
##
## Everything is checked before anything changes, so a refused stop leaves no trace. Static and without a memory.
@icon("res://assets/icons/icon_station_white.png")
class_name StopBuilder extends RefCounted

## Two stops on the same road or track are at least this far apart, in metres.
const MIN_STOP_DISTANCE: float = 2.0
const PLATFORM_TYPES: Array[String] = ["STATION_PASS", "STATION_GOODS"]


## Whether a session runs that stops can be built in.
static func is_available() -> bool:
	return is_instance_valid(Managers.interchanges) and Managers.interchanges.is_loaded \
		and is_instance_valid(Managers.stations) and Managers.stations.is_loaded \
		and is_instance_valid(Managers.road_stops) and Managers.road_stops.is_loaded


## What a stop costs. `station_type` as for build(); only the kinds of road stops differ in price.
static func cost(domain: StringName, station_type: String) -> int:
	return RoadStopTypeCatalog.get_type(station_type).cost if domain == EnumInfrDomain.ROAD else CompanyData.STOP_COST


#region Checks
## The road or track of `placement`, or null when it is gone.
static func line_of(placement: Dictionary) -> AbstractInfrLine:
	if placement.get("domain") == EnumInfrDomain.ROAD and is_instance_valid(Managers.roads):
		return Managers.roads.storage.find(placement.get("infrastructure_num"))
	if placement.get("domain") == EnumInfrDomain.RAIL and is_instance_valid(Managers.rails):
		return Managers.rails.track_storage.find(placement.get("infrastructure_num"))
	return null


## The stations a stop at `position` could join (StationReach.to_join()). One entry per station, sorted by its nearest stop, of any kind.
static func nearby_interchanges(position: Vector3) -> Array[InterchangeData]:
	var distances: Dictionary = {}
	var result: Array[InterchangeData] = []
	for interchange: InterchangeData in Managers.interchanges.interchanges:
		var nearest: float = INF
		for stop: AbstractStation in interchange.stops:
			nearest = minf(nearest, position.distance_squared_to(stop.position))
		if nearest <= StationReach.to_join(interchange) ** 2:
			result.append(interchange)
			distances[interchange.num] = nearest
	result.sort_custom(func(a: InterchangeData, b: InterchangeData) -> bool:
		return a.num < b.num if is_equal_approx(distances[a.num], distances[b.num]) else distances[a.num] < distances[b.num])
	return result


## Why no stop can stand at `placement`, or "". Also when the road or track was changed since it was captured.
static func placement_error(placement: Dictionary) -> String:
	var line: AbstractInfrLine = line_of(placement)
	if line == null or line.curve == null:
		return "The road or track is no longer available."
	var offset: float = placement.get("offset", -1.0)
	if not is_finite(offset) or offset < 0.0 or offset > line.curve.get_baked_length():
		return "The road or track has changed. Discard it and place it again."
	var nodes: Array = line.get_nodes()
	var node_index: int = placement.get("node_index", -1)
	if node_index < 0 or node_index >= nodes.size():
		return "The road or track has changed. Discard it and place it again."
	var position: Vector3 = line.curve.sample_baked(offset)
	if not position.is_equal_approx(placement.position):
		return "The road or track has changed. Discard it and place it again."
	for stop: AbstractStation in Managers.interchanges.stops_by_num.values():
		if stop.is_on_line(placement.domain, line.num) and position.distance_squared_to(stop.position) < MIN_STOP_DISTANCE * MIN_STOP_DISTANCE:
			return "A stop already exists at this location."
	return ""


## Everything that doesn't depend on the station: the place, the player's choices and the money.
static func _stop_error(placement: Dictionary, station_type: String, direction: Enums.RoadStopDirection) -> String:
	if not is_available():
		return "Station services are no longer available."
	var problem: String = placement_error(placement)
	if not problem.is_empty():
		return problem
	if placement.domain == EnumInfrDomain.RAIL and station_type not in PLATFORM_TYPES:
		return "Choose a passenger or goods stop."
	if placement.domain == EnumInfrDomain.ROAD and not station_type.is_empty() and not RoadStopTypeCatalog.has(station_type):
		return "Choose the kind of stop."
	if placement.domain == EnumInfrDomain.ROAD and Enums.RoadStopDirection.find_key(direction) == null:
		return "Choose the direction of travel."
	var company := CompanyData.current()
	return company.spending_error(cost(placement.domain, station_type)) if company != null else ""


## Why the stop can't join `station`, or "".
static func _joining_error(placement: Dictionary, station: InterchangeData) -> String:
	if station == null:
		return "The selected station is no longer there."
	if station not in nearby_interchanges(placement.origin):
		return "The selected station is no longer within %d m." % roundi(StationReach.to_join(station))
	if placement.domain == EnumInfrDomain.RAIL:
		for stop: AbstractStation in station.stops:
			if stop.is_on_line(EnumInfrDomain.RAIL, placement.infrastructure_num):
				return "This station already has a platform on this track."
	return ""


## Why no station called `title` can be opened for the stop, or "".
static func _opening_error(placement: Dictionary, title: String, town: TownData) -> String:
	if not nearby_interchanges(placement.origin).is_empty():
		return "A station is now nearby. Discard it and place it again."
	if title.strip_edges().is_empty():
		return "Enter a station name."
	return "Choose a town for the station." if town == null else ""
#endregion


## Why the stop can't be built like this, or "". Same arguments as build(), which asks here first; also for checking a stop
## that is only planned.
static func build_error(placement: Dictionary, interchange_num: int, title: String, town_num: int,
		station_type: String, direction: Enums.RoadStopDirection) -> String:
	var reason: String = _stop_error(placement, station_type, direction)
	if not reason.is_empty():
		return reason
	if interchange_num < 0:
		return _opening_error(placement, title, _find_town(town_num))
	return _joining_error(placement, Managers.interchanges.by_num.get(interchange_num))


#region Building
## Build the stop. It joins station `interchange_num`; -1 opens a new one called `title`, in town `town_num`.
## `station_type` is one of PLATFORM_TYPES for a platform, a key of RoadStopTypeCatalog for a road stop (empty: a
## shelter). `direction` counts for road stops only. Returns {"stop": the new stop}, or
## {"error": why not}.
static func build(placement: Dictionary, interchange_num: int, title: String, town_num: int,
		station_type: String, direction: Enums.RoadStopDirection) -> Dictionary:
	# 1. Check everything.
	var reason: String = build_error(placement, interchange_num, title, town_num, station_type, direction)
	if not reason.is_empty():
		return {"error": reason}
	var catalog: InterchangesLoader = Managers.interchanges
	var opens_station: bool = interchange_num < 0
	var station: InterchangeData = catalog.by_num.get(interchange_num)
	var town: TownData = _find_town(town_num) if opens_station else null
	var platform: RailPlatform3D = null
	if placement.domain == EnumInfrDomain.RAIL:
		var made: Dictionary = _make_platform(placement, station_type)
		if made.has("error"):
			return made
		platform = made.platform

	# 2. Register it with its station.
	if opens_station:
		station = catalog.create_runtime_interchange(title, town)
	var stop: AbstractStation = _make_road_stop(placement, station_type, direction) if platform == null else _make_rail_stop(placement, station_type)
	if catalog.register_stop(stop, station.num) != OK:
		if platform != null:
			platform.free()
		if opens_station:
			catalog.interchanges.erase(station)
			catalog.by_num.erase(station.num)
		return {"error": "The stop could not be registered."}

	# 3. Pay for it, put it into the world and connect the homes and industries around it.
	var company := CompanyData.current()
	if company != null:
		company.spend(cost(placement.domain, station_type))
	stop.connected_town = station.connected_town
	if station.connected_town != null:
		station.connected_town.connect_new_station(stop)
	if platform == null:
		Managers.road_stops.add_runtime_stop(stop)
	else:
		Managers.stations.add_runtime_stop(stop, platform)
	if is_instance_valid(Managers.world_services):
		Managers.world_services.reconnect_catchments()
	return {"stop": stop}


static func _find_town(town_num: int) -> TownData:
	for town: TownData in GlobalState.towns:
		if town.num == town_num:
			return town
	return null


## The platform for the scene, not yet in the tree: {"platform": it}, or {"error": why there is none}.
static func _make_platform(placement: Dictionary, station_type: String) -> Dictionary:
	if _platform_side(placement) not in [RailStationData.PlatformSide.RIGHT, RailStationData.PlatformSide.LEFT]:
		return {"error": "Choose a platform side."}
	var scenes: StationBuildingCatalog = StationBuildingCatalog.rail_platform(station_type)
	if scenes == null:
		return {"error": "The rail platform definition is unavailable."}
	var instance: Node = scenes.building_scene.instantiate()
	if not instance is RailPlatform3D:
		instance.free()
		return {"error": "The rail platform scene requires a RailPlatform3D root."}
	var platform := instance as RailPlatform3D
	if not is_instance_valid(platform.platform_mesh):
		platform.free()
		return {"error": "The rail platform is missing its BuildingMesh3D."}
	return {"platform": platform}


static func _platform_side(placement: Dictionary) -> RailStationData.PlatformSide:
	return placement.get("platform_side", RailStationData.PlatformSide.RIGHT) as RailStationData.PlatformSide


static func _make_road_stop(placement: Dictionary, station_type: String, direction: Enums.RoadStopDirection) -> RoadStationData:
	var stop := RoadStationData.new(Managers.interchanges.next_stop_num())
	stop.road_num = placement.infrastructure_num
	stop.station_type = station_type
	stop.direction = direction
	_put_at(stop, placement)
	return stop


static func _make_rail_stop(placement: Dictionary, station_type: String) -> RailStationData:
	var stop := RailStationData.new(Managers.interchanges.next_stop_num())
	stop.track_num = placement.infrastructure_num
	stop.station_type = station_type
	stop.platform_side = _platform_side(placement)
	stop.hide_building = placement.get("hide_platform", false)
	_put_at(stop, placement)
	return stop


## The clicked curve distance is kept as nearest node + offset, so later edits elsewhere on the line leave the stop alone.
static func _put_at(stop: AbstractStation, placement: Dictionary) -> void:
	stop.anchor = LineAnchor.at_curve_offset(line_of(placement), placement.offset)
	stop.position = placement.position
#endregion
