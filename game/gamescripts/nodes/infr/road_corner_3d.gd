@icon("res://assets/icons/nodes_3d/icon_road.svg")
## View of a rounded road corner (RoadCorner): the road's generated mesh along the rounded line that
## bridges the gap where both roads stop short of a sharp corner. Its ends meet the two shortened road
## meshes face to face, so the corner has no seam, gap or overlap; the shoulders run round it too.
##
## Built in code like the roads (RoadMeshBuilder), with the first road's type: same width, height,
## textures, render layers, visibility range and collision (vehicles stand on it like on the road). If
## the two roads are of different types, the corner takes the first road's look; at the second road the
## widths may differ.
##
## Has no data of its own, like TramConnector3D: RoadsLoader spawns these from RoadJoints.corners()
## after the roads and replaces them all when the network changes. The rounded line is in world
## coordinates, so the view stays at the origin.
##
## The texture carries on from the first road and into the second (RoadCorner.texture_offset(),
## RoadJoints.chain_textures()), so the corner shows no seam in the pattern either.
class_name RoadCorner3D extends Node3D

## The corner shown.
var corner: RoadCorner

## A view of `corner` looking like `look` (one of its two road views).
static func of(rounded: RoadCorner, look: RoadWay3D) -> RoadCorner3D:
	var view := RoadCorner3D.new()
	view.corner = rounded
	view.name = "RoadCorner_%d_%d" % [rounded.first.road.num, rounded.second.road.num]
	var path := Path3D.new()
	path.name = "CornerPath"
	path.curve = rounded.curve_from(rounded.first)
	view.add_child(path)
	var mesh: MeshInstance3D = RoadWay3D.new_mesh_instance("CornerMesh")
	view.add_child(mesh)
	var definition: RoadType = look.road.get_road_type() if look.road != null else null
	if definition != null:
		RoadWay3D.show_mesh(mesh, RoadMeshBuilder.for_type(path.curve, 0.0, path.curve.get_baked_length(), definition,
			rounded.texture_offset(), rounded.texture_reversed()))
	return view

func get_path_3d() -> Path3D:
	return $CornerPath

func get_corner_mesh() -> MeshInstance3D:
	return $CornerMesh
