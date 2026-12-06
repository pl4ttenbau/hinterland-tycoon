@icon("res://assets/icons/icon_station_white.png")
## Road stops and their bus shelter views. Loading the records is shared with rail stops in
## AbstractStopLoader; this class adds the shelters.
class_name RoadStopsLoader extends AbstractStopLoader

const SCENE_PATH := "res://scenes/subscenes/infr/station/bus_stop_3d.tscn"

## Road widths are not yet authored as infrastructure data. This is a visible,
## adjustable shelter offset, not a lane width or a movement/pathfinding rule.
@export var roadside_offset_metres: float = 4.0

var stops: Array[RoadStationData] = []
var containers_by_num: Dictionary = {}

#region Loading (see AbstractStopLoader)
func domain() -> StringName:
	return EnumInfrDomain.ROAD

func _line_store() -> AbstractInfrLineStore:
	return Managers.roads.storage if is_instance_valid(Managers.roads) else null

func _stop_list() -> Array:
	return self.stops
#endregion

func spawn_stops() -> void:
	for stop: RoadStationData in self.stops:
		if self.containers_by_num.has(stop.num):
			continue
		var view: BusStop3D = load(SCENE_PATH).instantiate()
		view.name = "BusStop_%d" % stop.num
		view.station = stop
		self.add_child(view)
		var road: RoadData = Managers.roads.storage.find(stop.road_num)
		view.configure_road_layout(road_heading(road, stop.anchor.curve_offset(road)), self.roadside_offset_metres)
		self.containers_by_num[stop.num] = view

func add_runtime_stop(stop: RoadStationData) -> void:
	register_stop(stop)
	spawn_stops()

func _free_view(stop: AbstractStation) -> void:
	var view: Node = self.containers_by_num.get(stop.num)
	self.containers_by_num.erase(stop.num)
	if is_instance_valid(view):
		view.queue_free()

## Direction of the road at a distance along its curve, flat, for turning shelters and previews.
static func road_heading(road: RoadData, offset: float) -> Vector3:
	if road.curve == null:
		road.build_curve()
	var length: float = road.curve.get_baked_length()
	var heading: Vector3 = road.curve.sample_baked(minf(length, offset + 0.2), true) \
		- road.curve.sample_baked(maxf(0.0, offset - 0.2), true)
	heading.y = 0.0
	return heading.normalized() if not heading.is_zero_approx() else Vector3.FORWARD

func _on_map_towns_loaded(_towns: Array[TownData]) -> void:
	if self.is_loaded:
		self.spawn_stops()
