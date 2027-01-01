## All PathDecoTypes, read from path_deco_types.json when first asked for.
##
## Not part of GameTypes like the other catalogs: that autoload does not run in the editor, where fences
## must be visible as well. It is also only decoration, so a broken entry is reported and left out
## instead of keeping the game from starting.
@tool
class_name PathDecoTypeCatalog extends RefCounted

const CATALOG_PATH := "res://game/jsondata/path_deco_types.json"
## Mesh and end piece paths in the JSON are relative to this folder.
const MESH_ROOT := "res://assets/meshes/deco/paths/"
## What a newly drawn line starts as; the type is then chosen in the Inspector.
const DEFAULT_KEY := &"rural_wood_fence_1"

static var _types: Dictionary[StringName, PathDecoType] = {}
static var _is_loaded: bool = false

## Null, with a warning, for an unknown key.
static func get_type(key: StringName) -> PathDecoType:
	_ensure_loaded()
	if not _types.has(key):
		push_warning("Unknown path deco type \"%s\"; see %s" % [key, CATALOG_PATH])
	return _types.get(key)

## In the order of the JSON.
static func get_keys() -> Array[StringName]:
	_ensure_loaded()
	return _types.keys()

## Read the JSON again, e.g. after editing it while the editor is open.
static func reload() -> void:
	_is_loaded = false
	_ensure_loaded()

static func _ensure_loaded() -> void:
	if _is_loaded:
		return
	# Set first: a broken file is reported once, not on every request.
	_is_loaded = true
	var problems: Array[String] = []
	_types = read_types(JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH)), problems)
	for problem: String in problems:
		push_error("%s: %s" % [CATALOG_PATH, problem])

#region Reading
## The usable entries of a parsed catalog. What is wrong with the others is added to `problems`.
static func read_types(parsed: Variant, problems: Array[String]) -> Dictionary[StringName, PathDecoType]:
	var types: Dictionary[StringName, PathDecoType] = {}
	if not parsed is Array:
		problems.append("must contain a JSON array")
		return types
	for entry: Variant in parsed:
		var type: PathDecoType = _read_type(entry, problems)
		if type == null:
			continue
		if types.has(type.key):
			problems.append("%s: key is used twice" % type.key)
			continue
		types[type.key] = type
	return types

static func _read_type(entry: Variant, problems: Array[String]) -> PathDecoType:
	if not entry is Dictionary or not entry.get("key") is String or entry["key"].strip_edges().is_empty():
		problems.append("entry without a key: %s" % str(entry))
		return null
	var type := PathDecoType.new()
	type.key = entry["key"]
	type.display_name = str(entry.get("name", type.key))
	for field: String in ["height_metres", "view_distance_metres"]:
		var metres: Variant = entry.get(field)
		if not (metres is float or metres is int) or metres <= 0:
			problems.append("%s: %s must be above zero" % [type.key, field])
			return null
		type.set(field, metres)
	var level: Variant = entry.get("level", false)
	if not level is bool:
		problems.append("%s: level must be true or false" % type.key)
		return null
	type.level = level
	type.mesh = _load_mesh(entry.get("mesh"))
	if type.mesh == null:
		problems.append("%s: no usable mesh at %s%s" % [type.key, MESH_ROOT, entry.get("mesh")])
		return null
	if entry.has("far_mesh") and not _read_far_mesh(type, entry, problems):
		return null
	if entry.has("end_piece") and not _read_end_piece(type, entry, problems):
		return null
	return type

static func _read_far_mesh(type: PathDecoType, entry: Dictionary, problems: Array[String]) -> bool:
	type.far_mesh = _load_mesh(entry["far_mesh"])
	if type.far_mesh == null:
		problems.append("%s: no usable far_mesh at %s%s" % [type.key, MESH_ROOT, entry["far_mesh"]])
		return false
	# With another length the posts would jump to other places when the meshes switch.
	if absf(PathDecoType.tile_length(type.far_mesh) - PathDecoType.tile_length(type.mesh)) > 0.01:
		problems.append("%s: far_mesh must be as long as mesh" % type.key)
		return false
	var metres: Variant = entry.get("far_from_metres")
	if not (metres is float or metres is int) or metres <= 0 or metres >= type.view_distance_metres:
		problems.append("%s: far_from_metres must be between zero and view_distance_metres" % type.key)
		return false
	type.far_from_metres = metres
	return true

static func _read_end_piece(type: PathDecoType, entry: Dictionary, problems: Array[String]) -> bool:
	type.end_piece = _load_resource(entry["end_piece"]) as PackedScene
	if type.end_piece == null:
		problems.append("%s: no end piece scene at %s%s" % [type.key, MESH_ROOT, entry["end_piece"]])
		return false
	type.end_piece_at = StringName(str(entry.get("end_piece_at", PathDecoType.AT_START)))
	if type.end_piece_at not in PathDecoType.END_PIECE_PLACES:
		problems.append("%s: end_piece_at must be start, end or both" % type.key)
		return false
	return true

static func _load_resource(relative_path: Variant) -> Resource:
	if not relative_path is String or not ResourceLoader.exists(MESH_ROOT + relative_path):
		return null
	return load(MESH_ROOT + relative_path)

## The path names either a mesh or a scene with one MeshInstance3D in it.
static func _load_mesh(relative_path: Variant) -> Mesh:
	var resource: Resource = _load_resource(relative_path)
	if resource is PackedScene:
		return _mesh_of_scene(resource)
	return resource as Mesh

## A scene usually sets the material on its MeshInstance3D. PathMesh3D only sees the mesh, so the
## materials are put into a copy of it; the imported mesh stays as it is.
static func _mesh_of_scene(scene: PackedScene) -> Mesh:
	var root: Node = scene.instantiate()
	var instances: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		instances.push_front(root)
	var result: Mesh = null
	if instances.size() == 1 and instances[0].mesh != null:
		var instance: MeshInstance3D = instances[0]
		result = instance.mesh.duplicate()
		for surface: int in range(result.get_surface_count()):
			result.surface_set_material(surface, instance.get_active_material(surface))
	root.free()
	return result
#endregion
