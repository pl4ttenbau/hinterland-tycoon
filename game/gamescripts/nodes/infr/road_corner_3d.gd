@icon("res://assets/icons/nodes_3d/icon_road.svg")
## View of a rounded road corner (RoadCorner): the road tile repeated along the rounded line that
## bridges the gap where both roads stop short of a sharp corner. Its ends meet the two shortened road
## meshes face to face, so the corner has no seam, gap or overlap.
##
## Built in code from one of the two road views: same tile, material, width profile, render layers,
## visibility range and collision (vehicles stand on it like on the road). If the two roads are of
## different types, the corner takes the first road's look; at the second road the widths may differ.
##
## Has no data of its own, like TramConnector3D: RoadsLoader spawns these from RoadJoints.corners()
## after the roads and replaces them all when the network changes. The rounded line is in world
## coordinates, so the view stays at the origin.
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
	var tile: PathMesh3D = RoadCorner3D._tile_like(look.get_road_mesh())
	view.add_child(tile)
	# Short corners get one shortened tile instead of a cut-off one, like short roads.
	InfrUtils.fit_short_path_mesh(tile, path.curve)
	tile.path_3d = path
	return view

func get_path_3d() -> Path3D:
	return $CornerPath

func get_corner_mesh() -> PathMesh3D:
	return $CornerMesh

## A fresh PathMesh3D set up like `source`: the full source tile (not a shortened one fitted to the
## source road), material, layers, visibility range, collision mode, every per-surface setting
## (surface_0/warp_along_curve, tilt, ...), and the width/height profile modifier RoadWay3D adds.
static func _tile_like(source: PathMesh3D) -> PathMesh3D:
	var tile := PathMesh3D.new()
	tile.name = "CornerMesh"
	var source_tile: Mesh = source.get_meta(InfrUtils.SOURCE_TILE_META) if source.has_meta(InfrUtils.SOURCE_TILE_META) else source.mesh
	tile.mesh = source_tile
	tile.set_meta(InfrUtils.SOURCE_TILE_META, source_tile)
	tile.material_override = source.material_override
	tile.layers = source.layers
	tile.visibility_range_end = source.visibility_range_end
	tile.visibility_range_end_margin = source.visibility_range_end_margin
	tile.collision_mode = source.collision_mode
	tile.cast_shadow = source.cast_shadow
	# The per-surface settings only exist once the mesh is set, as dynamic properties.
	for property: Dictionary in source.get_property_list():
		var property_name: String = property.name
		# triangle_count is computed by the addon, not a setting.
		if property_name.begins_with("surface_") and not property_name.ends_with("triangle_count"):
			tile.set(property_name, source.get(property_name))
	for child: Node in source.get_children():
		if child is PathModifier3D:
			var profile := PathModifier3D.new()
			profile.scale_modifier = (child as PathModifier3D).scale_modifier
			profile.position_modifier = (child as PathModifier3D).position_modifier
			tile.add_child(profile)
	return tile
