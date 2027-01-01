## Fences and walls placed on a map (PathDeco3D). How they follow the ground is tested in ground_path.
## godot --headless --path . --script res://tests/path_deco_test.gd -- --no-mcp
extends Node

const WOOD := &"rural_wood_fence_1"
const WALL := &"concrete_wall_1"
const SOVIET := &"soviet_concrete_fence"
const QUAY := &"bollwerk"

var failures: int = 0
var checks: int = 0

func _ready() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	get_tree().create_timer(30.0).timeout.connect(func() -> void: get_tree().quit(1))
	for method: String in ["test_mesh", "test_too_short", "test_sections", "test_far_mesh", "test_level_quay", "test_end_post", "test_end_piece_places", "test_closed_line", "test_editor_band", "test_saving", "test_dropdown"]:
		check(await call(method) == true, method + " completes without a runtime error")
	print("Path deco tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

## A line of the given length along X. Without a map around it, it stays at the drawn height.
func _fence(type_key: StringName, length: float) -> PathDeco3D:
	var fence := PathDeco3D.new()
	fence.type_key = type_key
	fence.curve = Curve3D.new()
	fence.curve.add_point(Vector3.ZERO)
	fence.curve.add_point(Vector3(length, 0, 0))
	return fence

func _shown_mesh(fence: PathDeco3D) -> Mesh:
	return fence._sections[0].near_mesh.mesh if not fence._sections.is_empty() else null

func _section_length(fence: PathDeco3D, index: int) -> float:
	return fence._sections[index].curve.get_baked_length()

func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame

func test_mesh() -> bool:
	var fence: PathDeco3D = _fence(WOOD, 20.0)
	add_child(fence)
	await _settle()
	var wood: PathDecoType = PathDecoTypeCatalog.get_type(WOOD)
	check(_shown_mesh(fence) == wood.mesh, "The fence shows the mesh of its type")
	check(fence._sections.size() == 1 and absf(_section_length(fence, 0) - 20.0) < 0.1, "The mesh runs along the ground line")
	check(fence._sections[0].near_mesh.visibility_range_end == wood.view_distance_metres, "The view distance comes from the type")
	fence.type_key = WALL
	check(_shown_mesh(fence) == PathDecoTypeCatalog.get_type(WALL).mesh, "Another type shows another mesh")
	fence.curve.add_point(Vector3(20, 0, 10))
	await _settle()
	check(absf(_section_length(fence, 0) - 30.0) < 0.1, "The mesh follows a longer line")
	fence.type_key = &""
	check(_shown_mesh(fence) == null, "Without a type there is no mesh")
	fence.free()
	return true

func test_too_short() -> bool:
	var fence: PathDeco3D = _fence(WALL, 2.0)
	add_child(fence)
	await _settle()
	check(_shown_mesh(fence) == null, "No mesh on a line shorter than one wall panel")
	fence.curve.set_point_position(1, Vector3(8, 0, 0))
	await _settle()
	check(_shown_mesh(fence) != null, "It appears once the line is long enough")
	fence.curve.set_point_position(1, Vector3(2, 0, 0))
	await _settle()
	check(_shown_mesh(fence) == null, "It goes again when the line gets too short")
	fence.free()
	return true

## Long lines are built in stretches, which must join between two tiles.
func test_sections() -> bool:
	var fence: PathDeco3D = _fence(WALL, 163.0)
	add_child(fence)
	await _settle()
	check(fence._sections.size() == 3, "163 m are built in three stretches: %d" % fence._sections.size())
	# What PathMesh3D makes of the whole line: as many tiles as fit, stretched to fill it.
	var tile: float = 163.0 / floorf(163.0 / PathDecoType.tile_length(fence.get_type().mesh))
	var end: Vector3 = Vector3.ZERO
	for index: int in range(fence._sections.size()):
		var section: PathDecoSection = fence._sections[index]
		var tiles: float = _section_length(fence, index) / tile
		check(absf(tiles - roundf(tiles)) < 0.01, "Stretch %d has whole tiles: %f" % [index, tiles])
		check(section.curve.get_point_position(0).is_equal_approx(end), "Stretch %d starts where the last one ended" % index)
		end = section.curve.get_point_position(section.curve.point_count - 1)
	check(end.is_equal_approx(Vector3(163, 0, 0)), "The last one reaches the end of the line: %s" % end)
	fence.curve.set_point_position(1, Vector3(40, 0, 0))
	await _settle()
	check(fence._sections.size() == 1, "A shorter line needs fewer")
	fence.free()
	return true

func test_far_mesh() -> bool:
	var fence: PathDeco3D = _fence(SOVIET, 20.0)
	add_child(fence)
	await _settle()
	var type: PathDecoType = fence.get_type()
	var section: PathDecoSection = fence._sections[0]
	check(section.far_mesh != null and section.far_mesh.mesh == type.far_mesh, "The far mesh is built as well")
	if section.far_mesh == null:
		return false
	check(section.near_mesh.visibility_range_end == type.far_from_metres and section.far_mesh.visibility_range_begin == type.far_from_metres, "One takes over from the other")
	check(section.near_mesh.visibility_range_end_margin == section.far_mesh.visibility_range_begin_margin, "Both switch at the same moment")
	check(section.far_mesh.visibility_range_end == type.view_distance_metres, "The far mesh is shown up to the view distance")
	fence.type_key = WALL
	check(section.far_mesh == null and section.near_mesh.visibility_range_end == fence.get_type().view_distance_metres, "A type without a far mesh shows its mesh all the way")
	fence.free()
	return true

## A quay keeps the height of its first point and hangs down from there.
func test_level_quay() -> bool:
	var quay: PathDeco3D = _fence(QUAY, 40.0)
	quay.curve.set_point_position(0, Vector3(0, 3, 0))
	quay.curve.add_point(Vector3(40, -2, 30))
	add_child(quay)
	await _settle()
	check(_shown_mesh(quay) != null, "The quay shows its mesh")
	check(_is_all_at(quay, 3.0), "The whole line is as high as its first point")
	quay.smooth = true
	await _settle()
	check(_is_all_at(quay, 3.0), "Also in a smooth bend")
	quay.smooth = false
	quay.type_key = WALL
	await _settle()
	check(not _is_all_at(quay, 3.0), "A wall uses the drawn heights again")
	quay.type_key = QUAY
	await _settle()
	check(_is_all_at(quay, 3.0), "Choosing the quay makes the line level")
	quay.free()
	return true

func _is_all_at(line: PathDeco3D, height: float) -> bool:
	for index: int in range(line.ground_curve.point_count):
		if absf(line.ground_curve.get_point_position(index).y - height) > 0.001:
			return false
	return line.ground_curve.point_count > 0

## The wooden fence is open at its start.
func test_end_post() -> bool:
	var fence: PathDeco3D = _fence(WOOD, 20.0)
	fence.curve.set_point_position(1, Vector3(20, 5, 0)) # uphill
	add_child(fence)
	await _settle()
	var post: Node3D = fence._start_piece
	check(post != null and fence._end_piece == null, "One post, at the start")
	if post == null:
		return false
	check(post.position.is_zero_approx(), "It stands on the first point: %s" % post.position)
	check(post.basis.y.is_equal_approx(Vector3.UP), "It is upright on a slope")
	check((-post.basis.z).is_equal_approx(Vector3.RIGHT), "It is turned along the fence")
	var visual: GeometryInstance3D = post.find_children("*", "GeometryInstance3D", true, false)[0]
	check(visual.layers == RenderLayers.DECO, "It is on the deco layer")
	check(visual.visibility_range_end == fence.get_type().view_distance_metres, "It disappears together with the fence")
	fence.curve.set_point_position(0, Vector3(0, 0, 4))
	await _settle()
	check(fence._start_piece == post and post.position.is_equal_approx(Vector3(0, 0, 4)), "The same post moves with the point")
	fence.type_key = WALL
	check(fence._start_piece == null, "A type without an end piece takes it away")
	fence.type_key = WOOD
	check(fence._start_piece != null, "It comes back with the type")
	fence.curve.set_point_position(1, Vector3(1, 0, 4))
	await _settle()
	check(fence._start_piece == null, "No lonely post on a line too short for the fence")
	fence.free()
	return true

func test_end_piece_places() -> bool:
	var fence: PathDeco3D = _fence(WOOD, 20.0)
	add_child(fence)
	await _settle()
	# A copy: the type in the catalog is shared with the other tests.
	var type := PathDecoType.new()
	type.end_piece = fence.get_type().end_piece
	type.view_distance_metres = 100.0
	type.end_piece_at = PathDecoType.AT_END
	fence._show_end_pieces(type)
	check(fence._start_piece == null and fence._end_piece != null, "Only at the end")
	type.end_piece_at = PathDecoType.AT_BOTH
	fence._show_end_pieces(type)
	check(fence._start_piece != null and fence._end_piece != null, "At both ends")
	if fence._end_piece != null:
		check(fence._end_piece.position.is_equal_approx(Vector3(20, 0, 0)), "The second one stands on the last point")
		check((-fence._end_piece.basis.z).is_equal_approx(Vector3.RIGHT), "It is turned along the fence too")
	fence.free()
	return true

func test_closed_line() -> bool:
	var fence: PathDeco3D = _fence(WOOD, 20.0)
	fence.curve.add_point(Vector3(20, 0, 20))
	fence.curve.add_point(Vector3.ZERO)
	add_child(fence)
	await _settle()
	check(_shown_mesh(fence) != null and fence._start_piece == null, "A fence all the way round has no open end")
	fence.free()
	return true

## Tests do not run as the editor, so the band is asked for directly.
func test_editor_band() -> bool:
	var fence: PathDeco3D = _fence(WALL, 2.0)
	add_child(fence)
	await _settle()
	check(fence._preview == null, "The game shows no band")
	fence._show_preview(true, 1.67)
	var band: AABB = fence._preview.mesh.get_aabb()
	check(absf(band.size.x - 1.92) < 0.01 and absf(band.size.y - 1.67) < 0.01, "The band is as long and high as the wall: %s" % band)
	fence._show_preview(false, 1.67)
	check(fence._preview.mesh.get_surface_count() == 0, "The band disappears when there is a mesh")
	fence.free()
	return true

## Only the drawn curve and the settings belong in the map file.
func test_saving() -> bool:
	var fence: PathDeco3D = _fence(WOOD, 20.0)
	add_child(fence)
	await _settle()
	var scene := PackedScene.new()
	check(scene.pack(fence) == OK, "A fence can be saved")
	check(scene.get_state().get_node_count() == 1, "The generated mesh is not saved")
	fence.free()
	var loaded: PathDeco3D = scene.instantiate()
	add_child(loaded)
	await _settle()
	check(loaded.type_key == WOOD and loaded.curve.point_count == 2, "Type and drawn curve are loaded")
	check(_shown_mesh(loaded) != null, "A loaded fence builds its mesh again")
	loaded.free()
	return true

func test_dropdown() -> bool:
	var fence := PathDeco3D.new()
	for property: Dictionary in fence.get_property_list():
		if property.name == "type_key":
			check(property.hint == PROPERTY_HINT_ENUM and WALL in property.hint_string.split(","), "The Inspector offers the types: %s" % property.hint_string)
	fence.free()
	return true
