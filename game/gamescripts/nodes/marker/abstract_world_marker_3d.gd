@tool
@abstract
class_name AbstractWorldMarker3D extends Marker3D
## A marker that stands on a world map's terrain while editing: the GPS cursor, industry placeholders
## and the like. Gives them all one "Place On Ground" button and one way to find the map's terrain.
## Placeholders do not snap to the ground when the game spawns them, so their authored height counts.
## Not undoable, like the other editor tools: the map's history is in git.

@export_tool_button("Place On Ground", "ToolMove")
var place_on_ground = do_place_on_ground

## Drop the marker onto the terrain straight below (or above) it. Off the terrain, or over a hole,
## Terrain3D has no height (NaN); the marker then keeps its height and a warning says why.
func do_place_on_ground() -> void:
	var terrain: Terrain3D = get_editor_terrain()
	if terrain == null or terrain.data == null:
		return
	var height: float = terrain.data.get_surface_height(global_position)
	if not is_finite(height):
		Loggie.warn("Cannot place %s on the ground: no terrain at this position" % name)
		return
	global_position.y = height

## The world map this marker belongs to: an ancestor, or in the editor the scene being edited.
func _get_world_map() -> WorldMapScene:
	var node: Node = self
	while node != null:
		if node is WorldMapScene:
			return node as WorldMapScene
		node = node.get_parent()
	if Engine.is_editor_hint():
		return EditorInterface.get_edited_scene_root() as WorldMapScene
	return null

## The map's terrain; in a scene without a WorldMapScene the first Terrain3D found in it.
## Subclasses and tests may override this to supply a terrain of their own.
func get_editor_terrain(report_missing: bool = true) -> Terrain3D:
	var world: WorldMapScene = _get_world_map()
	if world != null and is_instance_valid(world.terrain):
		return world.terrain
	var scene_root: Node = world
	if scene_root == null and Engine.is_editor_hint():
		scene_root = EditorInterface.get_edited_scene_root()
	if scene_root is Terrain3D:
		return scene_root as Terrain3D
	if scene_root != null:
		# Include instanced terrain nodes; they need not belong to this scene.
		var candidates: Array[Node] = scene_root.find_children("*", "Terrain3D", true, false)
		if not candidates.is_empty():
			return candidates[0] as Terrain3D
	if report_missing:
		Loggie.warn("Cannot place %s: no Terrain3D found in the world scene" % name)
	return null
