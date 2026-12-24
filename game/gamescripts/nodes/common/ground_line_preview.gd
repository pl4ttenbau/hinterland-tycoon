## Editor only: a see-through purple band showing where a PathDeco3D runs and how high it is, for as long
## as it has no mesh to show. Godot itself only draws the curve as it was drawn, which may hang far above
## the terrain or lie below it.
@tool
class_name GroundLinePreview extends MeshInstance3D

## Purple, because roads (orange), rails (black) and trams (red) already have their colours in the editor.
const FACE_COLOR := Color(0.6, 0.2, 0.9, 0.5)
## Share of each face left open on both sides, so the single metres can be told apart and counted.
const GAP: float = 0.04

func _init() -> void:
	name = "GroundLinePreview"
	mesh = ImmediateMesh.new()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED # visible from both sides
	material.albedo_color = FACE_COLOR
	material_override = material

## One upright face between every two points of the ground curve, which are at most a metre apart.
func show_curve(ground_curve: Curve3D, height: float) -> void:
	var faces: ImmediateMesh = mesh
	faces.clear_surfaces()
	if ground_curve == null or ground_curve.point_count < 2:
		return
	var up := Vector3.UP * height
	faces.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for index: int in range(ground_curve.point_count - 1):
		var from: Vector3 = ground_curve.get_point_position(index)
		var to: Vector3 = ground_curve.get_point_position(index + 1)
		var left: Vector3 = from.lerp(to, GAP)
		var right: Vector3 = to.lerp(from, GAP)
		for corner: Vector3 in [left, right, right + up, left, right + up, left + up]:
			faces.surface_add_vertex(corner)
	faces.surface_end()
