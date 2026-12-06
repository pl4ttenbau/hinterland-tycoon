@icon("res://assets/icons/icon_map_white.png")
class_name MapSpawner extends Node

@export var terrain_container: WorldMapScene

func spawn_map(map_data: MapData):
	if not Managers.are_world_services_initialized() or Managers.map_spawner != self:
		push_error("Cannot spawn a map before world services are initialized")
		return
	var tscn_path := map_data.get_scene_file_path()
	Loggie.info("Loading map scene from %s" % tscn_path)
	if not ResourceLoader.exists(tscn_path):
		# Without this the player silently stays in the placeholder world.
		push_error("Map \"%s\" can't start: its scene %s does not exist" % [map_data.key, tscn_path])
		return
	var packed_scene: PackedScene = ResourceLoader.load(tscn_path)
	var node: Node = packed_scene.instantiate() if packed_scene != null else null
	var scene: WorldMapScene = node as WorldMapScene
	if scene == null:
		if node != null:
			node.free()
		push_error("Map \"%s\" can't start: its scene %s did not load as a WorldMapScene (see the errors above)" % [map_data.key, tscn_path])
		return
	self.register_scene(scene)
	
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
