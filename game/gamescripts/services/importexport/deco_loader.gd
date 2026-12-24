## Holds a map's decoration: everything placed under it in the map scene, such as fences (PathDeco3D),
## houses or carts. A map has one, directly below its WorldMapScene; find it with find() or ensure(), not
## by its node name.
##
## In the game it still spawns the old fences from decoration.json too, until those have moved into the
## map scenes. The file is still called deco_loader.gd for that reason: the maps refer to it.
@tool
@icon("res://assets/icons/icon_deco_white.png")
class_name WorldDeco extends Node

## Only the name a newly created node gets; nothing looks it up.
const DEFAULT_NAME := "Deco"

@export var splines: Array[DecoSplineData] = []
@export var static_objs: Array[DecoObjectData] = []

@export var outer_splines: Array[DecoSpline3D] = []

#region Finding it
## The decoration node of a map, or null if the map has none.
static func find(world: Node) -> WorldDeco:
	for child: Node in world.get_children():
		if child is WorldDeco:
			return child as WorldDeco
	return null

## The same, but a map without one gets it, saved with the map.
static func ensure(world: Node) -> WorldDeco:
	var deco: WorldDeco = find(world)
	if deco == null:
		deco = WorldDeco.new()
		deco.name = DEFAULT_NAME
		world.add_child(deco, true)
		deco.owner = world
	return deco
#endregion

func _enter_tree() -> void:
	# The managers and the map being played only exist in the game.
	if Engine.is_editor_hint():
		return
	Managers.deco = self
	SignalBus.map_spawned.connect(Callable(self, "_on_world_spawned"))
	
func _ready() -> void:
	if Engine.is_editor_hint():
		return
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
