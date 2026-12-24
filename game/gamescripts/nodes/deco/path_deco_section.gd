## A stretch of a PathDeco3D, about 50 m long: the type's mesh repeated along it, plus the simpler far mesh if
## the type has one.
##
## Godot measures the distance for hiding and switching from the middle of a mesh's bounding box. For one mesh
## over a whole long fence that middle can be hundreds of metres away while the camera is right beside its end;
## in short stretches it is always close enough to be right.
@tool
class_name PathDecoSection extends Path3D

## Going away, a mesh switches this much behind its distance, and coming back this much before it. Otherwise it
## would flicker for a camera standing exactly there.
const SWITCH_MARGIN_METRES: float = 3.0

var near_mesh: PathMesh3D
## Null if the type has no far mesh; the near one is then shown up to the view distance.
var far_mesh: PathMesh3D

## `along` must be at least one tile long, see PathDecoType.tile_length().
func show_type(type: PathDecoType, along: Curve3D) -> void:
	curve = along
	if near_mesh == null:
		near_mesh = _add_mesh("Near")
	_set_mesh(near_mesh, type.mesh)
	if type.far_mesh == null:
		if far_mesh != null:
			far_mesh.free()
			far_mesh = null
		show_until(near_mesh, type.view_distance_metres)
		return
	show_until(near_mesh, type.far_from_metres)
	if far_mesh == null:
		far_mesh = _add_mesh("Far")
	_set_mesh(far_mesh, type.far_mesh)
	far_mesh.visibility_range_begin = type.far_from_metres
	far_mesh.visibility_range_begin_margin = SWITCH_MARGIN_METRES
	show_until(far_mesh, type.view_distance_metres)

## Hides `visual` beyond `distance`, at once: fading would make whole stretches see-through (user's choice).
static func show_until(visual: GeometryInstance3D, distance: float) -> void:
	visual.visibility_range_end = distance
	visual.visibility_range_end_margin = SWITCH_MARGIN_METRES
	visual.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

func _add_mesh(mesh_name: String) -> PathMesh3D:
	var path_mesh := PathMesh3D.new()
	path_mesh.name = mesh_name
	path_mesh.layers = RenderLayers.DECO
	add_child(path_mesh)
	path_mesh.path_3d = self
	return path_mesh

## Setting a mesh rebuilds everything, so only when it is another one.
func _set_mesh(path_mesh: PathMesh3D, mesh: Mesh) -> void:
	if path_mesh.mesh != mesh:
		path_mesh.mesh = mesh
