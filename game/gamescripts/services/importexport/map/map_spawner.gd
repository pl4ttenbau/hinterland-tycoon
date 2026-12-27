@icon("res://assets/icons/icon_map_white.png")
class_name MapSpawner extends Node

@export var terrain_container: WorldMapScene

## Load the map's scene and place it in the world. Returns "" on success, else why the map can't
## start: without it the player would silently stay in the placeholder world.
func spawn_map(map_data: MapData) -> String:
	if not Managers.are_world_services_initialized() or Managers.map_spawner != self:
		return _failed(map_data, "the world services are not ready")
	var tscn_path := map_data.get_scene_file_path()
	Loggie.info("Loading map scene from %s" % tscn_path)
	if not ResourceLoader.exists(tscn_path):
		return _failed(map_data, "its scene %s does not exist" % tscn_path)
	var packed_scene: PackedScene = ResourceLoader.load(tscn_path)
	var node: Node = packed_scene.instantiate() if packed_scene != null else null
	var scene: WorldMapScene = node as WorldMapScene
	if scene == null:
		if node != null:
			node.free()
		return _failed(map_data, "its scene %s did not load as a WorldMapScene (see the errors above in the log)" % tscn_path)
	self.register_scene(scene)
	return ""


func _failed(map_data: MapData, problem: String) -> String:
	push_error("Map \"%s\" can't start: %s" % [map_data.key, problem])
	return "The map can't start: %s." % problem

func place_terrain_scene(_terrain_container: WorldMapScene):
	self.add_child(_terrain_container)
	
func register_scene(instanciated_scene: WorldMapScene):
	# This is a runtime instance; the saved editor scene remains untouched.
	for editor_node_name: String in ["EditorObjects", EditorCache.NODE_NAME]:
		var editor_node: Node = instanciated_scene.get_node_or_null(editor_node_name)
		if editor_node:
			editor_node.free()
	self.terrain_container = instanciated_scene
	self.place_terrain_scene(instanciated_scene)
	# finished
	Loggie.info("Terrain has been spawned")
	SignalBus.map_spawned.emit(self.terrain_container)

func _on_map_selected(map_obj: MapData):
	Loggie.info("Map Selected!")
	self.spawn_map(map_obj)
