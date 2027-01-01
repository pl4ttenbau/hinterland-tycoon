## A fence, wall or quay on the map: a PathDecoType repeated along a drawn line that follows the ground, or
## stays level if the type says so (then the first point sets the height of the top edge).
##
## Placed as a node in the map scene, under Deco. Only the drawn curve, the type and the switches are
## saved; the mesh is built from them, in the editor and in the game alike.
@tool
@icon("res://assets/icons/nodes_3d/icon_path_deco.svg")
class_name PathDeco3D extends GroundPath3D

## Used for the editor's band while no type is chosen.
const DEFAULT_HEIGHT_METRES: float = 1.0
## Long lines are built in stretches of about this length, see PathDecoSection.
const SECTION_METRES: float = 50.0
## A line whose ends are closer together than this goes all the way round and has no open end.
const CLOSED_DISTANCE_METRES: float = 0.1

## Key of a PathDecoType, from path_deco_types.json.
@export var type_key: StringName:
	set(value):
		type_key = value
		_rebuild()
		# A level type runs along another line than one that follows the ground.
		request_update()

## Show the mesh, one after the other along the line. Made here and not saved. Empty while there is no mesh.
var _sections: Array[PathDecoSection] = []
## The type's end piece at the first and at the last point; null where there is none. Not saved either.
var _start_piece: Node3D
var _end_piece: Node3D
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

func _is_level() -> bool:
	var type: PathDecoType = get_type()
	return type != null and type.level

func _rebuild() -> void:
	# While a scene loads, the type is set before the node is in the tree and before the ground is known;
	# _on_ground_curve_updated() then calls this again.
	if not is_inside_tree():
		return
	var type: PathDecoType = get_type()
	var has_mesh: bool = type != null and _fits_mesh(type.mesh)
	_show_mesh(type if has_mesh else null)
	_show_end_pieces(type if has_mesh else null)
	if Engine.is_editor_hint():
		var height: float = type.height_metres if type != null else DEFAULT_HEIGHT_METRES
		# A level type hangs down from its line, and so does its band.
		_show_preview(not has_mesh, -height if type != null and type.level else height)

## PathMesh3D needs room for at least one whole tile, and reports an error otherwise.
func _fits_mesh(mesh: Mesh) -> bool:
	return ground_curve.point_count >= 2 and ground_curve.get_baked_length() >= PathDecoType.tile_length(mesh)

#region Mesh
## Null takes the mesh away.
func _show_mesh(type: PathDecoType) -> void:
	var stretches: Array[Curve3D] = []
	if type != null:
		stretches = _split_between_tiles(PathDecoType.tile_length(type.mesh))
	while _sections.size() > stretches.size():
		_sections.pop_back().free()
	while _sections.size() < stretches.size():
		var section := PathDecoSection.new()
		# Internal and without an owner: not in the scene tree dock, never saved.
		add_child(section, false, Node.INTERNAL_MODE_BACK)
		_sections.append(section)
	for index: int in range(stretches.size()):
		_sections[index].show_type(type, stretches[index])

## Cuts the line into stretches of about SECTION_METRES, but only where one tile ends and the next begins.
## PathMesh3D fits as many whole tiles as it can and stretches them to fill the line; cut anywhere else, every
## stretch would have tiles of another length.
func _split_between_tiles(tile: float) -> Array[Curve3D]:
	var length: float = GroundCurve.length_of(ground_curve)
	var tiles: int = maxi(1, floori(length / tile))
	var count: int = clampi(roundi(length / SECTION_METRES), 1, tiles)
	var cuts := PackedFloat32Array()
	for index: int in range(1, count):
		cuts.append(roundf(float(index) * tiles / count) * length / tiles)
	return GroundCurve.split(ground_curve, cuts)
#endregion

#region End pieces
## The repeated mesh leaves an open end where its last tile has no post of its own; the type says where.
## Null takes the pieces away.
func _show_end_pieces(type: PathDecoType) -> void:
	var is_open: bool = type != null and not _is_closed()
	_start_piece = _update_piece(_start_piece, type.end_piece if is_open and type.has_end_piece_at_start() else null)
	_end_piece = _update_piece(_end_piece, type.end_piece if is_open and type.has_end_piece_at_end() else null)
	for piece: Node3D in [_start_piece, _end_piece]:
		if piece == null:
			continue
		var at_start: bool = piece == _start_piece
		var end: int = 0 if at_start else ground_curve.point_count - 1
		piece.transform = Transform3D(_upright_basis(at_start), ground_curve.get_point_position(end))
		_apply_visibility(piece, type)

func _is_closed() -> bool:
	var first: Vector3 = ground_curve.get_point_position(0)
	var last: Vector3 = ground_curve.get_point_position(ground_curve.point_count - 1)
	return first.distance_to(last) < CLOSED_DISTANCE_METRES

## Keeps `piece` if it already is an instance of `scene`: while a point is dragged, only its place changes.
func _update_piece(piece: Node3D, scene: PackedScene) -> Node3D:
	if piece != null:
		if scene != null and piece.scene_file_path == scene.resource_path:
			return piece
		piece.free()
	if scene == null:
		return null
	var created: Node3D = scene.instantiate()
	# Internal and without an owner, like the mesh: never saved.
	add_child(created, false, Node.INTERNAL_MODE_BACK)
	return created

## Turned like the tiles, which have their -Z axis along the line, but upright: a post does not lean on a
## slope. Points right above each other give no direction, so the next one further along is used.
func _upright_basis(at_start: bool) -> Basis:
	var last: int = ground_curve.point_count - 1
	var end: Vector3 = ground_curve.get_point_position(0 if at_start else last)
	for step: int in range(1, last + 1):
		var inner: Vector3 = ground_curve.get_point_position(step if at_start else last - step)
		var along: Vector3 = inner - end if at_start else end - inner
		along.y = 0.0
		if along.length() > 0.01:
			return Basis.looking_at(along)
	return Basis.IDENTITY

## Same layer and view distance as the mesh, or a lonely post would stay when the fence disappears.
func _apply_visibility(piece: Node3D, type: PathDecoType) -> void:
	var visuals: Array[Node] = piece.find_children("*", "GeometryInstance3D", true, false)
	if piece is GeometryInstance3D:
		visuals.push_front(piece)
	for visual: GeometryInstance3D in visuals:
		visual.layers = RenderLayers.DECO
		PathDecoSection.show_until(visual, type.view_distance_metres)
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
