## The catalog of fences and walls (PathDecoTypeCatalog, path_deco_types.json).
## godot --headless --path . --script res://tests/path_deco_types_test.gd -- --no-mcp
extends Node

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
	for method: String in ["test_shipped_catalog", "test_materials", "test_far_mesh", "test_end_pieces", "test_broken_entries"]:
		check(call(method) == true, method + " completes without a runtime error")
	print("Path deco type tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

func _shipped() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(PathDecoTypeCatalog.CATALOG_PATH))

## Fails when a file named in the JSON was moved or renamed: Godot does not update paths in JSON.
func test_shipped_catalog() -> bool:
	var problems: Array[String] = []
	var types: Dictionary[StringName, PathDecoType] = PathDecoTypeCatalog.read_types(_shipped(), problems)
	check(problems.is_empty(), "The shipped catalog has no problems: %s" % "; ".join(problems))
	check(types.size() == _shipped().size(), "Every entry is loaded")
	check(PathDecoTypeCatalog.get_keys() == types.keys(), "The catalog lists the keys of the JSON")
	check(types.has(PathDecoTypeCatalog.DEFAULT_KEY), "The type of newly drawn fences exists")
	for type: PathDecoType in types.values():
		check(type.mesh.get_aabb().size.z > type.mesh.get_aabb().size.x, "%s lies along Z, as PathMesh3D needs it" % type.key)
		var bounds: AABB = type.mesh.get_aabb()
		# A level type hangs from its line, so its height counts downwards.
		var height: float = -bounds.position.y if type.level else bounds.end.y
		check(absf(type.height_metres - height) < 0.1, "%s: height_metres is %f, but its mesh is %f high" % [type.key, type.height_metres, height])
		check(not type.level or absf(bounds.end.y) < 0.1, "%s: the top edge of a level type is on the line" % type.key)
	return true

func test_materials() -> bool:
	for key: StringName in PathDecoTypeCatalog.get_keys():
		var mesh: Mesh = PathDecoTypeCatalog.get_type(key).mesh
		for surface: int in range(mesh.get_surface_count()):
			check(mesh.surface_get_material(surface) != null, "%s has a material on surface %d" % [key, surface])
	return true

func test_far_mesh() -> bool:
	var soviet: PathDecoType = PathDecoTypeCatalog.get_type(&"soviet_concrete_fence")
	check(soviet != null and soviet.far_mesh != null and soviet.far_from_metres > 0.0, "The Soviet fence has a far mesh")
	if soviet == null or soviet.far_mesh == null:
		return false
	check(soviet.far_mesh.get_faces().size() < soviet.mesh.get_faces().size(), "It has fewer triangles")
	check(soviet.far_mesh.surface_get_material(0) != null, "It has a material")
	check(PathDecoTypeCatalog.get_type(&"concrete_wall_1").far_mesh == null, "The wall has none")
	return true

func test_end_pieces() -> bool:
	var wood: PathDecoType = PathDecoTypeCatalog.get_type(&"rural_wood_fence_1")
	check(wood != null and wood.has_end_piece_at_start() and not wood.has_end_piece_at_end(), "The wooden fence gets a post at its start only")
	var soviet: PathDecoType = PathDecoTypeCatalog.get_type(&"soviet_concrete_fence")
	check(soviet != null and soviet.has_end_piece_at_start() and not soviet.has_end_piece_at_end(), "So does the Soviet fence")
	var wall: PathDecoType = PathDecoTypeCatalog.get_type(&"concrete_wall_1")
	check(wall != null and not wall.has_end_piece_at_start() and not wall.has_end_piece_at_end(), "The wall needs no end piece")
	return true

func test_broken_entries() -> bool:
	var good: Dictionary = _shipped()[0]
	var changes: Array[Dictionary] = [{"key": ""}, {"mesh": "gone.tscn"}, {"end_piece": "gone.tscn"}, {"end_piece_at": "middle"}, {"view_distance_metres": 0}, {"height_metres": -1}, {"level": "yes"},
		{"far_mesh": "gone.tscn", "far_from_metres": 60}, {"far_mesh": good["mesh"]}, {"far_mesh": good["mesh"], "far_from_metres": 5000},
		{"far_mesh": "concrete_wall_1/concrete_wall_1.tscn", "far_from_metres": 60}]
	for change: Dictionary in changes:
		var problems: Array[String] = []
		var types := PathDecoTypeCatalog.read_types([good.merged(change, true)], problems)
		check(types.is_empty() and problems.size() == 1, "Left out and reported: %s" % change)
	var twice: Array[String] = []
	check(PathDecoTypeCatalog.read_types([good, good], twice).size() == 1 and twice.size() == 1, "A key used twice is reported")
	var no_list: Array[String] = []
	check(PathDecoTypeCatalog.read_types(null, no_list).is_empty() and no_list.size() == 1, "A file that is no JSON array is reported")
	return true
