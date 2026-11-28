@icon("res://assets/icons/nodes_3d/icon_road.svg")
## View of a road crossing (RoadCrossing): one flat patch over the middle, where the shortened road
## ends and the roads passing through would otherwise overlap. A fan of triangles from the centre to
## the outline, with collision so vehicles drive on it like on the roads.
##
## Looks like the widest road there: its material, with the patch's UVs squeezed into the part of the
## texture that the road tile shows across its drivable width (asphalt_region()). The road textures are
## atlases (asphalt next to grass and gravel), so the patch cannot simply repeat the texture; it
## stretches that one region over the whole patch instead, which reads as plain road surface.
##
## Has no data of its own, like RoadCorner3D: RoadsLoader spawns these from RoadJoints.crossings()
## after the roads and replaces them all when the network changes. In world coordinates, at the origin.
class_name RoadCrossing3D extends Node3D

## How far inside the asphalt region the UVs stay, as a share of its size: keeps the shoulders'
## grass from bleeding in at the region's edges through texture filtering.
const REGION_INSET: float = 0.08

## The crossing shown.
var crossing: RoadCrossing

## A patch over `covered`, looking like `look` (the view of RoadCrossing.widest_road()).
static func of(covered: RoadCrossing, look: RoadWay3D) -> RoadCrossing3D:
	var view := RoadCrossing3D.new()
	view.crossing = covered
	view.name = "RoadCrossing_%d" % view.get_instance_id()
	var road_mesh: PathMesh3D = look.get_road_mesh()
	var patch := MeshInstance3D.new()
	patch.name = "PatchMesh"
	patch.mesh = build_mesh(covered.centre(), covered.outline(), asphalt_region(look))
	patch.material_override = road_mesh.material_override
	patch.layers = road_mesh.layers
	patch.visibility_range_end = road_mesh.visibility_range_end
	patch.visibility_range_end_margin = road_mesh.visibility_range_end_margin
	patch.cast_shadow = road_mesh.cast_shadow
	view.add_child(patch)
	# On the default layer, CollisionLayers.WORLD, like the roads: road vehicles drive on it and
	# ground probes find it.
	var body := StaticBody3D.new()
	body.name = "PatchBody"
	var shape := CollisionShape3D.new()
	var surface: ConcavePolygonShape3D = patch.mesh.create_trimesh_shape()
	if surface != null:
		# Hit from either side: wheels must not fall through whichever way the faces turned out.
		surface.backface_collision = true
		shape.shape = surface
	body.add_child(shape)
	view.add_child(body)
	return view

func get_patch_mesh() -> MeshInstance3D:
	return $PatchMesh

## The fan from `centre` to the closed `outline` (counter-clockwise seen from above, as
## RoadCrossing.outline() gives it), normals up, UVs mapped from plan view into `region`.
## Godot draws clockwise triangles as front faces, so each triangle runs centre, next, previous.
static func build_mesh(centre: Vector3, outline: Array[Vector3], region: Rect2) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	if outline.size() < 3:
		return tool.commit()
	var bounds := Rect2(Vector2(outline[0].x, outline[0].z), Vector2.ZERO)
	for point: Vector3 in outline:
		bounds = bounds.expand(Vector2(point.x, point.z))
	# One scale for both axes, so the texture is stretched evenly.
	var extent: float = maxf(bounds.size.x, bounds.size.y)
	var inner := region.grow_individual(-region.size.x * REGION_INSET, -region.size.y * REGION_INSET,
		-region.size.x * REGION_INSET, -region.size.y * REGION_INSET)
	for index: int in outline.size():
		var next: Vector3 = outline[(index + 1) % outline.size()]
		for corner: Vector3 in [centre, next, outline[index]]:
			var plan := (Vector2(corner.x, corner.z) - bounds.position) / maxf(extent, 0.001)
			tool.set_normal(Vector3.UP)
			tool.set_uv(inner.position + plan * inner.size)
			tool.add_vertex(corner)
	return tool.commit()

## The part of the road texture shown across the road's drivable width: the UV bounds of the source
## tile's upward-facing vertices within that width (80 % of it, clear of the shoulders). Falls back to
## all upward-facing vertices, then to the whole texture.
static func asphalt_region(look: RoadWay3D) -> Rect2:
	var road_mesh: PathMesh3D = look.get_road_mesh()
	var tile: Mesh = road_mesh.get_meta(InfrUtils.SOURCE_TILE_META) if road_mesh.has_meta(InfrUtils.SOURCE_TILE_META) else road_mesh.mesh
	if tile == null or tile.get_surface_count() == 0:
		return Rect2(0, 0, 1, 1)
	var arrays: Array = tile.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	if uvs.size() != vertices.size():
		return Rect2(0, 0, 1, 1)
	var half: float = look.source_drivable_width_metres * 0.5 * 0.8
	var within: Rect2 = Rect2()
	var any_top: Rect2 = Rect2()
	var found_within: bool = false
	var found_top: bool = false
	for index: int in vertices.size():
		if normals.size() == vertices.size() and normals[index].y < 0.5:
			continue
		if not found_top:
			any_top = Rect2(uvs[index], Vector2.ZERO)
			found_top = true
		else:
			any_top = any_top.expand(uvs[index])
		if half > 0.0 and absf(vertices[index].x) <= half:
			if not found_within:
				within = Rect2(uvs[index], Vector2.ZERO)
				found_within = true
			else:
				within = within.expand(uvs[index])
	if found_within and within.size.x > 0.0 and within.size.y > 0.0:
		return within
	if found_top and any_top.size.x > 0.0 and any_top.size.y > 0.0:
		return any_top
	return Rect2(0, 0, 1, 1)
