## All roads, or all railway or tram tracks, on the minimap: one mesh in world metres, moved and turned as a whole. Its look
## (width, colours, dashes) is in its material in minimap.tscn, see minimap_line.gdshader.
class_name MinimapLineLayer extends MeshInstance2D

## The triangles of each line by the instance id of its curve, so that building one road doesn't mean calculating
## hundreds.
var _ribbons: Dictionary[int, MinimapRibbon] = {}
## What the mesh was made from, see _state_of().
var _state: PackedInt64Array = []


## Show `lines` (an array of any AbstractInfrLine class). Does nothing if they are the same as last time. Returns whether
## there was something new.
func take(lines: Array) -> bool:
	var state: PackedInt64Array = _state_of(lines)
	if state == _state:
		return false
	var old_points: Dictionary[int, int] = {}
	for index: int in range(0, _state.size(), 2):
		old_points[_state[index]] = _state[index + 1]
	var ribbons: Dictionary[int, MinimapRibbon] = {}
	var corners: PackedVector2Array = []
	var uvs: PackedVector2Array = []
	for line: AbstractInfrLine in lines:
		if line.curve == null:
			continue
		var id: int = line.curve.get_instance_id()
		var known: bool = _ribbons.has(id) and old_points.get(id, -1) == line.curve.point_count
		var ribbon: MinimapRibbon = _ribbons[id] if known else MinimapRibbon.of_curve(line.curve)
		ribbons[id] = ribbon
		corners.append_array(ribbon.corners)
		uvs.append_array(ribbon.uvs)
	_ribbons = ribbons
	_state = state
	mesh = _mesh_of(corners, uvs)
	return true


func show_view(view: MinimapView) -> void:
	transform = view.world_to_map()
	var drawn := material as ShaderMaterial
	drawn.set_shader_parameter("pixels_per_metre", view.pixels_across / view.metres_across)
	drawn.set_shader_parameter("centre", view.centre)
	drawn.set_shader_parameter("radius_pixels", view.radius())


## Curve and number of points of every line, one after the other. Building, removing or splitting a road or changing where
## it joins another gives a different list.
static func _state_of(lines: Array) -> PackedInt64Array:
	var state: PackedInt64Array = []
	for line: AbstractInfrLine in lines:
		# A line gets its curve while the map loads.
		if line.curve != null:
			state.append(line.curve.get_instance_id())
			state.append(line.curve.point_count)
	return state


static func _mesh_of(corners: PackedVector2Array, uvs: PackedVector2Array) -> ArrayMesh:
	# A mesh without triangles is an error.
	if corners.is_empty():
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = corners
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return made
