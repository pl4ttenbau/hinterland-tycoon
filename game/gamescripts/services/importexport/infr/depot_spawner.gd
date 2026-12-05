@icon("res://assets/icons/icon_depot_white.png")
class_name DepotLoader extends Node


@export var rail_depots: Array[RailDepotData] = []
@export var rail_containers: Array[RailDepot3D] = []
@export var road_depots: Array[RoadDepotData] = []
@export var road_containers: Array[RoadDepot3D] = []
@export var tram_depots: Array[TramDepotData] = []
@export var tram_containers: Array[TramDepot3D] = []

#region Loading
## All depots of a map are in one file, world/<map>/jsondata/vehicles_depots.json, with one list per
## network: "railDepots", "roadDepots", "tramDepots". Each network's depots load after its tracks
## (see the callbacks below and WorldServicesCoordinator.load_map_data).
const DEPOTS_FILE_STEM := "vehicles_depots"

func load_rail_depots(map_key: String = GlobalState.selected_map_name) -> void:
	for depot_dict: Dictionary in DepotLoader.read_section(map_key, "railDepots"):
		self.rail_depots.append(RailDepotData.of_json(depot_dict))
	GlobalState.rail_depots = self.rail_depots

func load_road_depots(map_key: String = GlobalState.selected_map_name) -> void:
	for depot_dict: Dictionary in DepotLoader.read_section(map_key, "roadDepots"):
		self.road_depots.append(RoadDepotData.of_json(depot_dict))
	GlobalState.road_depots = self.road_depots

## Tram depots stand at tram track ends, so they load after the tram tracks (see load_map_data).
func load_tram_depots(map_key: String = GlobalState.selected_map_name) -> void:
	for depot_dict: Dictionary in DepotLoader.read_section(map_key, "tramDepots"):
		self.tram_depots.append(TramDepotData.of_json(depot_dict))
	GlobalState.tram_depots = self.tram_depots

## The depot records of one network, e.g. "roadDepots". A map without a depots file, or without that
## list, simply has no such depots: an empty list, with a note in the log. Entries that aren't objects
## are skipped with an error, so one broken entry doesn't take the other depots with it.
static func read_section(map_key: String, section: String) -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	var path: String = MapPaths.json(map_key, DEPOTS_FILE_STEM)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if not parsed is Dictionary or not parsed.get(section) is Array:
		Loggie.info("Map %s has no %s" % [map_key, section])
		return records
	for entry: Variant in parsed[section]:
		if entry is Dictionary:
			records.append(entry)
		else:
			push_error("%s in %s: every depot must be an object, skipped %s" % [section, path, str(entry)])
	Loggie.info("Loading %d %s.." % [records.size(), section])
	return records
#endregion

#region Spawning: Rail Depots
## Station objects are created with the rail tracks, but instanciated one by one here
func spawn_rail_depots():
	Loggie.info("Spawning depots..")
	for depot_obj: RailDepotData in self.rail_depots:
		var rail_depot_3d: RailDepot3D = self.spawn_single_rail_depot(depot_obj)
		self.rail_containers.append(rail_depot_3d)

func spawn_single_rail_depot(depot_obj: RailDepotData) -> RailDepot3D:
	# Keep the authored num: lookups and click references rely on it.
	var rail_depot_3d: RailDepot3D = depot_obj.spawn()
	self.add_child(rail_depot_3d, true)
	rail_depot_3d.adjust_rotation()
	return rail_depot_3d
#endregion

#region Spawning: Road Depots
func spawn_road_depots():
	Loggie.info("Spawning depots..")
	for depot_obj: RoadDepotData in self.road_depots:
		var road_depot_3d: RoadDepot3D = self.spawn_single_road_depot(depot_obj)
		if road_depot_3d != null:
			self.road_containers.append(road_depot_3d)

func spawn_single_road_depot(depot_obj: RoadDepotData) -> RoadDepot3D:
	var road: RoadWay3D = Managers.roads.storage.get_container_by_num(depot_obj.road_num)
	if road == null:
		return null
	# Preserve the authored ID used by lookup and click references.
	var road_depot_3d: RoadDepot3D = depot_obj.spawn()
	self.add_child(road_depot_3d, true)
	if not road_depot_3d.align_to_road(road.get_path_3d()):
		Loggie.warn("Cannot align road depot %d to road %d" % [depot_obj.num, depot_obj.road_num])
		road_depot_3d.free()
		return null
	return road_depot_3d
#endregion

#region Spawning: Tram Depots
func spawn_tram_depots() -> void:
	for depot_obj: TramDepotData in self.tram_depots:
		var tram_depot_3d: TramDepot3D = self.spawn_single_tram_depot(depot_obj)
		if tram_depot_3d != null:
			self.tram_containers.append(tram_depot_3d)

## The depot stands at its tram track's end. It aligns to the track's own curve (a copy of the road's),
## so it needs no tram track view.
func spawn_single_tram_depot(depot_obj: TramDepotData) -> TramDepot3D:
	var track: TramTrackData = Managers.tram_tracks.storage.find(depot_obj.tram_track_num) as TramTrackData \
		if is_instance_valid(Managers.tram_tracks) else null
	if track == null:
		Loggie.warn("Tram depot %d stands at missing tram track %d" % [depot_obj.num, depot_obj.tram_track_num])
		return null
	var tram_depot_3d: TramDepot3D = TramDepot3D.of(depot_obj)
	self.add_child(tram_depot_3d, true)
	if not tram_depot_3d.align_to_track(track.ensure_curve()):
		Loggie.warn("Cannot align tram depot %d to tram track %d" % [depot_obj.num, depot_obj.tram_track_num])
		tram_depot_3d.free()
		return null
	return tram_depot_3d
#endregion

#region Callbacks
# RAIL
func _on_rails_loaded(_rails: Array[RailTrackData]) -> void:
	self.load_rail_depots()

func _on_rails_spawned(_rails: Array[RailTrack3D]) -> void:
	self.spawn_rail_depots()

# ROAD
func _on_roads_loaded(_roads: Array[RoadData]) -> void:
	load_road_depots()

func _on_roads_spawned() -> void:
	spawn_road_depots()
	# Tram track lies on roads; its depots spawn with the road depots.
	spawn_tram_depots()
#endregion
