@icon("res://assets/icons/nodes_3d/icon_road.svg")
## View of a road crossing (RoadCrossing): one flat patch over the middle, where the shortened road
## ends and the roads passing through would otherwise overlap. A fan of triangles from the centre to
## the outline, with collision so vehicles drive on it like on the roads.
##
## Looks like the widest road there: its roadway material (RoadMeshBuilder.material()), with the
## texture laid out in metres in plan view, so it shows at the same scale as on the road. Not yet
## aligned to the main road (a later step of the generated-roads plan).
##
## Round the patch, wherever no road continues beyond its edge, a shoulder ring (RoadMeshBuilder.ring(),
## child "ShoulderMesh"): the same shoulder and slope as beside the roads, so the patch does not end in
## a bare edge above the terrain, and the shortened roads' shoulders carry on round it.
##
## Has no data of its own, like RoadCorner3D: RoadsLoader spawns these from RoadJoints.crossings()
## after the roads and replaces them all when the network changes. In world coordinates, at the origin.
class_name RoadCrossing3D extends Node3D

## The crossing shown.
var crossing: RoadCrossing

## A patch over `covered`, looking like `look` (the view of RoadCrossing.widest_road()).
static func of(covered: RoadCrossing, look: RoadWay3D) -> RoadCrossing3D:
	var view := RoadCrossing3D.new()
	view.crossing = covered
	view.name = "RoadCrossing_%d" % view.get_instance_id()
	var patch: MeshInstance3D = RoadWay3D.new_mesh_instance("PatchMesh")
	view.add_child(patch)
	var shoulder: MeshInstance3D = RoadWay3D.new_mesh_instance("ShoulderMesh")
	view.add_child(shoulder)
	var definition: RoadType = look.road.get_road_type() if look.road != null else null
	if definition == null or definition.texture == null:
		return view
	var mesh: ArrayMesh = build_mesh(covered.centre(), covered.outline(), definition.texture.metres)
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, RoadMeshBuilder.material(definition.texture))
	RoadWay3D.show_mesh(patch, mesh)
	if definition.shoulder != null:
		var ring: ArrayMesh = RoadMeshBuilder.ring(covered.shoulder_runs(), definition.shoulder)
		if ring.get_surface_count() > 0:
			ring.surface_set_material(0, RoadMeshBuilder.material(definition.shoulder))
		RoadWay3D.show_mesh(shoulder, ring)
	return view

func get_patch_mesh() -> MeshInstance3D:
	return $PatchMesh

func get_shoulder_mesh() -> MeshInstance3D:
	return $ShoulderMesh

## The fan from `centre` to the closed `outline` (counter-clockwise seen from above, as
## RoadCrossing.outline() gives it), normals up, UVs from plan view in units of `metres` (the texture's
## size on the road), so the patch shows the texture at the road's scale.
## Godot draws clockwise triangles as front faces, so each triangle runs centre, next, previous.
static func build_mesh(centre: Vector3, outline: Array[Vector3], metres: Vector2) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	if outline.size() < 3:
		return tool.commit()
	for index: int in outline.size():
		var next: Vector3 = outline[(index + 1) % outline.size()]
		for corner: Vector3 in [centre, next, outline[index]]:
			tool.set_normal(Vector3.UP)
			tool.set_uv(Vector2(corner.x / metres.x, corner.z / metres.y))
			tool.add_vertex(corner)
	tool.generate_tangents()
	return tool.commit()
