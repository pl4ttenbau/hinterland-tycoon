## A fence or wall on the map: a PathDecoType repeated along a drawn line that follows the ground.
##
## Placed as a node in the map scene, under Deco. Only the drawn curve, the type and the switches are
## saved; the mesh is built from them, in the editor and in the game alike.
@tool
@icon("res://assets/icons/nodes_3d/icon_path_deco.svg")
class_name PathDeco3D extends GroundPath3D

## Used for the editor's band while no type is chosen.
const DEFAULT_HEIGHT_METRES: float = 1.0
## The mesh fades out over the last tenth of its view distance instead of vanishing at once.
const FADE_SHARE: float = 0.1

## Key of a PathDecoType, from path_deco_types.json.
@export var type_key: StringName:
	set(value):
		type_key = value
		_rebuild()

## Repeats the type's mesh along `_mesh_path`. Both are made here and not saved.
var _path_mesh: PathMesh3D
## PathMesh3D reads its curve from a Path3D node. That cannot be this node, whose curve is the drawn one.
var _mesh_path: Path3D
## Editor only, while there is no mesh to show.
var _preview: GroundLinePreview

func _on_ground_curve_updated() -> void:
	_rebuild()

## Show the types of the JSON as a dropdown.
func _validate_property(property: Dictionary) -> void:
	if property.name == "type_key":
		property.hint = PROPERTY_HINT_ENUM
		property.hint_string = ",".join(PackedStringArray(PathDecoTypeCatalog.get_keys()))

func get_type() -> PathDecoType:
	return PathDecoTypeCatalog.get_type(type_key) if not type_key.is_empty() else null

func _rebuild() -> void:
	# While a scene loads, the type is set before the node is in the tree and before the ground is known;
	# _on_ground_curve_updated() then calls this again.
	if not is_inside_tree():
		return
	var type: PathDecoType = get_type()
	var has_mesh: bool = type != null and _fits_mesh(type.mesh)
	_show_mesh(type if has_mesh else null)
	if Engine.is_editor_hint():
		_show_preview(not has_mesh, type.height_metres if type != null else DEFAULT_HEIGHT_METRES)

## PathMesh3D needs room for at least one whole tile, and reports an error otherwise.
func _fits_mesh(mesh: Mesh) -> bool:
	var bounds: AABB = mesh.get_aabb()
	# As PathMesh3D measures it: a tile reaches from its origin, even if its geometry starts later.
	var tile_length: float = maxf(0.0, bounds.end.z) - minf(0.0, bounds.position.z)
	return ground_curve.point_count >= 2 and ground_curve.get_baked_length() >= tile_length

#region Mesh
## Null takes the mesh away.
func _show_mesh(type: PathDecoType) -> void:
	if type == null:
		if _path_mesh != null:
			_path_mesh.mesh = null
		return
	if _path_mesh == null:
		_create_path_mesh()
	_mesh_path.curve = ground_curve
	if _path_mesh.mesh != type.mesh:
		_path_mesh.mesh = type.mesh
	_path_mesh.visibility_range_end = type.view_distance_metres
	_path_mesh.visibility_range_end_margin = type.view_distance_metres * FADE_SHARE

func _create_path_mesh() -> void:
	_path_mesh = PathMesh3D.new()
	_path_mesh.name = "PathMesh3D"
	_path_mesh.layers = RenderLayers.DECO
	_mesh_path = Path3D.new()
	_mesh_path.name = "GroundPath"
	_path_mesh.add_child(_mesh_path)
	_path_mesh.path_3d = _mesh_path
	# Internal and without an owner: not in the scene tree dock, never saved.
	add_child(_path_mesh, false, Node.INTERNAL_MODE_BACK)
#endregion

#region Editor preview
## A purple band where the mesh is missing (no type yet, line too short), so the line can still be found.
func _show_preview(shown: bool, height: float) -> void:
	if _preview == null:
		if not shown:
			return
		_preview = GroundLinePreview.new()
		add_child(_preview, false, Node.INTERNAL_MODE_BACK)
	_preview.show_curve(ground_curve if shown else null, height)
#endregion
