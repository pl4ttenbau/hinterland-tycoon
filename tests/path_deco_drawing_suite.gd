## Drawing fences on the terrain with the editor's Create Path Deco tool (PathDecoDrawingTool).
## godot --headless --path . --script res://tests/path_deco_drawing_test.gd -- --no-mcp
extends Node

const WOOD := &"rural_wood_fence_1"

var failures: int = 0
var checks: int = 0
var world: WorldMapScene
var deco: WorldDeco
var tool: PathDecoDrawingTool

func _ready() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	get_tree().create_timer(30.0).timeout.connect(func() -> void: get_tree().quit(1))
	var previous_world: WorldMapScene = GlobalState.world_container
	_create_world()
	for method: String in ["test_draft", "test_finish_and_undo", "test_without_deco_node"]:
		tool = PathDecoDrawingTool.new()
		tool.begin(world)
		check(await call(method) == true, method + " completes without a runtime error")
		tool.clear()
	world.free()
	GlobalState.world_container = previous_world
	print("Path deco drawing tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

## A ramp that rises 1 m per 10 m along X: the ground at x is x / 10.
func _create_world() -> void:
	world = WorldMapScene.new()
	var terrain := Terrain3D.new()
	terrain.vertex_spacing = 10.0
	world.add_child(terrain)
	world.terrain = terrain
	# Named differently on purpose: the tool must find it by its class.
	deco = WorldDeco.new()
	deco.name = "Scenery"
	world.add_child(deco)
	get_tree().root.add_child(world)
	var image := Image.create(256, 256, false, Image.FORMAT_RF)
	for x: int in range(256):
		image.fill_rect(Rect2i(x, 0, 1, 256), Color(x, 0, 0, 1))
	terrain.data.import_images([image, null, null], Vector3.ZERO, 0.0, 1.0)

func _point_at(x: float, z: float) -> void:
	tool.update_pointer(null, Vector2.ZERO, Vector3(x, x / 10.0, z), true)

func _click(x: float, z: float) -> void:
	_point_at(x, z)
	tool.add_point(tool.placement)

func test_draft() -> bool:
	check(not tool.finish(null), "Nothing drawn, nothing created")
	_click(100, 50)
	_click(100, 50)
	check(tool.points.size() == 1, "A double click adds one point")
	_point_at(120, 50)
	var band: AABB = tool.preview.mesh.get_aabb()
	check(absf(band.size.x - 19.92) < 0.01 and absf(band.position.y - 10.0) < 0.02, "The preview reaches to the pointer, on the ground: %s" % band)
	check(absf(band.end.y - 13.24) < 0.02, "It is as high as the fence: %s" % band)
	tool.hide_pointer()
	tool.add_point(Vector3(200, 0, 0))
	check(tool.points.size() == 1, "No point where there is no terrain")
	_click(120, 50)
	tool.remove_last()
	check(tool.points.size() == 1, "Backspace removes the last point")
	tool.restart()
	check(tool.points.is_empty() and tool.world == world, "Esc drops the draft and keeps the map")
	check(tool.preview.owner == null, "The preview stays out of the map file")
	return true

func test_finish_and_undo() -> bool:
	var history := InfrDrawingSuite.History.new()
	_click(100, 50)
	_click(140, 50)
	_click(140, 80)
	check(tool.finish(history), "Two or more points make a fence")
	check(deco.get_child_count() == 1 and tool.points.is_empty(), "It is under the map's WorldDeco, and the tool is ready for the next one")
	var fence: PathDeco3D = deco.get_child(0)
	check(fence.owner == world and fence.type_key == WOOD, "It is saved with the map and starts as the default type")
	check(fence.position.is_equal_approx(Vector3(100, 10, 50)), "The node stands at the first point: %s" % fence.position)
	check(fence.to_global(fence.curve.get_point_position(2)).is_equal_approx(Vector3(140, 14, 80)), "Every point is where it was clicked")
	await get_tree().process_frame
	await get_tree().process_frame
	check(fence.ground_curve.point_count == 71 and fence._path_mesh.mesh != null, "The fence follows the ground and shows its mesh")
	history.undo.undo()
	check(deco.get_child_count() == 0, "Undo removes the fence")
	history.undo.redo()
	check(deco.get_child_count() == 1 and fence.owner == world, "Redo brings it back")
	_click(200, 50)
	_click(220, 50)
	tool.finish(history)
	check(deco.get_child_count() == 2 and deco.get_child(1).curve != fence.curve, "Every fence has a curve of its own")
	history.undo.clear_history()
	history.undo.free()
	return true

func test_without_deco_node() -> bool:
	var history := InfrDrawingSuite.History.new()
	deco.free()
	check(WorldDeco.find(world) == null, "The map has no WorldDeco now")
	_click(100, 50)
	_click(140, 50)
	check(tool.finish(history), "A map without a WorldDeco works too")
	var created: WorldDeco = WorldDeco.find(world)
	check(created != null and created.owner == world and created.get_child_count() == 1, "It gets one, with the fence in it")
	history.undo.clear_history()
	history.undo.free()
	return true
