@icon("res://assets/icons/icon_station_white.png")
## Rail stops (platforms) and their RailStation3D parents. Loading the records is shared with road
## stops in AbstractStopLoader; this class adds the rail views.
class_name StationsHolder extends AbstractStopLoader

const STATION_3D_SCENE_PATH = "res://scenes/subscenes/infr/station/rail_station_3d.tscn"

@export var stations_objs: Array[RailStationData] = []

#region Loading (see AbstractStopLoader)
func domain() -> StringName:
	return EnumInfrDomain.RAIL

func _line_store() -> AbstractInfrLineStore:
	return Managers.rails.track_storage if is_instance_valid(Managers.rails) else null

func _stop_list() -> Array:
	return self.stations_objs

func _on_stops_loaded() -> void:
	GlobalState.station_objs = self.stations_objs
#endregion

#region RailStationData & RailStation3D
func create_3d_stations() -> void:
	for station_obj: RailStationData in stations_objs:
		create_station_3d(station_obj)

func add_runtime_stop(station: RailStationData, building: RailPlatform3D) -> void:
	register_stop(station)
	create_station_3d(station)
	spawn_platform(station, building)

## The stop's RailStation3D holds its platform too, so freeing it takes both.
func _free_view(stop: AbstractStation) -> void:
	for child: Node in self.get_children():
		if child is RailStation3D and child.station == stop:
			child.queue_free()

func create_station_3d(station_obj: RailStationData):
	var instance: RailStation3D = load(STATION_3D_SCENE_PATH).instantiate()
	instance.station = station_obj
	# Inventory discovery and transfer both use the station view's position.
	instance.station_pos = station_obj.position
	self.add_child(instance, true)
	instance.name = RailStation3D.STATION_NAME_FORMAT % [station_obj.town_name, station_obj.station_name]

func get_station_3d_with_num(_station_num: int) -> RailStation3D:
	for any_child: Node in self.get_children():
		if any_child is RailStation3D:
			if any_child.station.num == _station_num:
				return any_child as RailStation3D
	Loggie.warn("Cannot find RailStation3D object for station num %d" % _station_num)
	return null

## The rail stops on one track, typed; see AbstractStopLoader.stops_on_line().
func stops_on_track(track_num: int) -> Array[RailStationData]:
	var found: Array[RailStationData] = []
	found.assign(self.stops_on_line(track_num))
	return found
#endregion

#region Platforms
## Platforms are spawned once the RailStation3D parents exist (create_3d_stations, after the towns).
func spawn_platforms():
	Loggie.info("Spawning stations..")
	for station: RailStationData in self.stations_objs:
		self.spawn_platform(station)
	SignalBus.rail_stops_spawned.emit()

## The platform view of one stop, placed under its RailStation3D and turned to the track.
func spawn_platform(station: RailStationData, building: RailPlatform3D = null) -> RailStop3D:
	var platform: RailStop3D = RailStop3D.of(station, building)
	station.platform_view = platform
	var station_3d: RailStation3D = self.get_station_3d_with_num(station.num)
	platform.position = station_3d.to_local(station.position)
	station_3d.add_child(platform, true)
	platform.adjust_rotation_from_track()
	return platform
#endregion

#region Callbacks
func _on_stations_loaded(_stations: Array[RailStationData]) -> void:
	self.spawn_platforms()

func _on_map_towns_loaded(_map_towns: Array[TownData]):
	# Data and interchange membership were resolved before terrain/town spawning.
	if not self.is_loaded:
		return
	self.create_3d_stations()
	SignalBus.stations_loaded.emit(self.stations_objs)
#endregion

func _exit_tree() -> void:
	# Stops can outlive their scene through global/editor references; drop the views they point to.
	for station: RailStationData in self.stations_objs:
		station.platform_view = null
	self.stations_objs.clear()
	self.by_num.clear()
