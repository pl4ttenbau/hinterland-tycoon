## Draws fences and walls by clicking on the terrain. Godot's own curve tools cannot start one on a big
## map: they place points at the depth of the node instead of on the ground.
##
## Has the same methods for pointer, points and finishing as InfrDrawingTool, so the plugin passes input
## to whichever of the two is active. Without a cache or JSON: a finished fence is a PathDeco3D node in
## the map scene, saved together with the map. It starts as PathDecoTypeCatalog.DEFAULT_KEY; the type is
## chosen afterwards, in the Inspector of the selected fence.
@tool
class_name PathDecoDrawingTool extends RefCounted

## Clicks closer together than this (metres) are taken as an accidental double click.
const MIN_POINT_DISTANCE: float = 0.1

var world: WorldMapScene
var points: Array[Vector3] = []
var placement: Vector3
var placement_valid: bool = false
var preview: GroundLinePreview

func begin(map: WorldMapScene) -> void:
	clear()
	world = map
	# No owner: the preview never enters the saved scene.
	preview = GroundLinePreview.new()
	world.add_child(preview)

func clear() -> void:
	if is_instance_valid(preview):
		preview.free()
	preview = null
	world = null
	points.clear()
	placement_valid = false

## Drop the draft and start over, still on the same map.
func restart() -> void:
	if is_instance_valid(world):
		begin(world)

func hide_pointer() -> void:
	placement_valid = false
	redraw()

func update_pointer(_camera: Camera3D, _mouse: Vector2, terrain_point: Vector3, terrain_valid: bool) -> void:
	placement_valid = terrain_valid
	placement = terrain_point
	redraw()

func add_point(_terrain_position: Vector3) -> void:
	if placement_valid and _is_new_point():
		points.append(placement)
	redraw()

func remove_last() -> void:
	points.pop_back()
	redraw()

func _is_new_point() -> bool:
	return points.is_empty() or points.back().distance_to(placement) >= MIN_POINT_DISTANCE

## Shows the draft as it will stand on the ground, up to the pointer.
func redraw() -> void:
	if not is_instance_valid(preview) or not is_instance_valid(world):
		return
	var draft := Curve3D.new()
	for point: Vector3 in points:
		draft.add_point(point)
	if placement_valid and not points.is_empty() and _is_new_point():
		draft.add_point(placement)
	var type: PathDecoType = PathDecoTypeCatalog.get_type(PathDecoTypeCatalog.DEFAULT_KEY)
	var height: float = type.height_metres if type != null else PathDeco3D.DEFAULT_HEIGHT_METRES
	preview.show_curve(GroundCurve.follow(draft, world.get_height_at), height)

## Turn the draft into a node of the map. `history` is the editor's undo history (or a test's).
func finish(history: Object) -> bool:
	if points.size() < 2 or not is_instance_valid(world):
		return false
	var parent: WorldDeco = WorldDeco.ensure(world)
	var deco: PathDeco3D = _create_deco()
	history.create_action("Create Path Deco", UndoRedo.MERGE_DISABLE, world)
	history.add_do_method(parent, "add_child", deco, true)
	history.add_do_method(deco, "set_owner", world)
	history.add_undo_method(parent, "remove_child", deco)
	history.add_do_reference(deco)
	history.commit_action()
	points.clear()
	hide_pointer()
	return true

## The node stands at the first point, so its handle is where the fence is. WorldMapScene and WorldDeco are plain nodes
## without a position of their own, so its position is the place on the map.
func _create_deco() -> PathDeco3D:
	var deco := PathDeco3D.new()
	# Not named after the type, which is likely to change.
	deco.name = "PathDeco"
	deco.type_key = PathDecoTypeCatalog.DEFAULT_KEY
	deco.position = points[0]
	deco.curve = Curve3D.new()
	for point: Vector3 in points:
		deco.curve.add_point(point - points[0])
	return deco
