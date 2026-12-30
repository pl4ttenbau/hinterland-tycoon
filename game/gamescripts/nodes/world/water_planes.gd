## The water of a map for shaders that only know the ground: lakes, rivers and the sea are horizontal PlaneMeshes below the
## terrain, and there is water where the ground lies lower than such a plane. The grass (terrain_grass.gd) stays out of it,
## the minimap draws it blue.
##
## The shader needs these uniforms:
##   uniform int water_count = 0;
##   uniform mat4 water_inverse[32];  // world -> the plane's own space
##   uniform vec4 water_limits[32];   // x, y: half the plane's size there; z: height of the surface in the world
@tool
class_name WaterPlanes extends RefCounted

## Shader arrays have a fixed size. The same number stands in the shaders.
const MOST: int = 32
## Metres above the surface that still count as wet, so nothing grows right at the edge.
const SHORE: float = 0.15


## Hand the water below `terrain` to `material`.
static func bind(material: ShaderMaterial, terrain: Node) -> void:
	var inverses: Array[Transform3D] = []
	var limits: PackedVector4Array = []
	for node: Node in terrain.find_children("*", "MeshInstance3D", true, false):
		var surface := node as MeshInstance3D
		# A QuadMesh is a PlaneMesh too, but stands upright: Terrain3D has a tiny one for finding the mouse.
		if not surface.mesh is PlaneMesh or (surface.mesh as PlaneMesh).orientation != PlaneMesh.FACE_Y:
			continue
		if absf(surface.global_basis.y.normalized().dot(Vector3.UP)) < 0.99:
			continue
		if inverses.size() == MOST:
			push_warning("More than %d water planes on this map; the rest is ignored" % MOST)
			break
		var size: Vector2 = (surface.mesh as PlaneMesh).size * 0.5
		inverses.append(surface.global_transform.affine_inverse())
		limits.append(Vector4(size.x, size.y, surface.global_position.y + SHORE, 0.0))
	material.set_shader_parameter("water_count", inverses.size())
	# The whole array has to be filled, also on maps without water.
	while inverses.size() < MOST:
		inverses.append(Transform3D.IDENTITY)
		limits.append(Vector4.ZERO)
	material.set_shader_parameter("water_inverse", inverses)
	material.set_shader_parameter("water_limits", limits)
