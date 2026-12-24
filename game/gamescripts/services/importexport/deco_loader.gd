@icon("res://assets/icons/icon_deco_white.png")
class_name DecoSpawner extends Node


@export var splines: Array[DecoSplineData] = []
@export var static_objs: Array[DecoObjectData] = []

@export var outer_splines: Array[DecoSpline3D] = []

func _enter_tree() -> void:
	Managers.deco = self
	SignalBus.map_spawned.connect(Callable(self, "_on_world_spawned"))
	
func _ready() -> void:
	self.load_static_deco()
	self.load_deco_splines()
	Loggie.info("deco precreated")
	
func load_static_deco():
	pass

#region Deco Splines
func load_deco_splines():
	var json_path = MapPaths.json(GlobalState.selected_map_name, "decoration")
	if ! FileAccess.file_exists(json_path):
		Loggie.warn("Deco.Json doesnt exist at \"%s\"" % json_path)
		return
	var json_str: String = FileAccess.get_file_as_string(json_path)
	# load splines
	for spline_dict in JSON.parse_string(json_str).splines:
		self.splines.append(DecoSplineData.from_dict(spline_dict))
	
func spawn_deco_splines(world: WorldMapScene) -> void:
	for spline_obj in self.splines:
		var outer_spline := spline_obj.spawn()
		# Before add_child, so the mesh is not first built with the heights from the JSON.
		outer_spline.follow_ground(world.get_height_at)
		self.outer_splines.append(outer_spline)
		self.add_child(outer_spline)
#endregion	

#region Event Callbacks
func _on_world_spawned(container: WorldMapScene):
	spawn_deco_splines(container)
#endregion
