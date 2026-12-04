@icon("res://assets/icons/nodes_3d/icon_road.svg")
## View of a road crossing (RoadCrossing): one flat patch over the middle, where the shortened road
## ends and the roads passing through would otherwise overlap. A fan of triangles from the centre to
## the outline, with collision so vehicles drive on it like on the roads.
##
## Looks like the widest road there: its roadway material (RoadMeshBuilder.roadway_material()), with that
## road's texture continued over the crossing as if the road ran on through it
## (RoadCrossing.texture_frame()): on a passing road the patch shows exactly the texture beneath it,
## and at the main road's ends the texture carries straight on. Beyond that road's edges, where side
## roads come in, a directional texture is mirrored rather than repeated, so its edge pattern doesn't
## appear again in the middle of a side road; the fan's triangles are cut along both edge lines for
## that. Side roads still meet the patch with a seam.
##
## The patch lies RoadCrossing.LIFT above the roads it meets. Along the edges where it meets them
## (RoadCrossing.skirt_edges()) a skirt hangs down to below their surface, so the step doesn't show as
## a dark slit from the road side. The skirt is drawn but left out of the collision.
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
	var mesh: ArrayMesh = build_mesh(covered.centre(), covered.outline(), covered.texture_frame(), definition.texture,
		definition.drivable_width_metres, covered.skirt_edges())
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, RoadMeshBuilder.roadway_material(definition))
	RoadWay3D.show_mesh(patch, mesh)
	if definition.shoulder != null and definition.slope != null:
		var ring: ArrayMesh = RoadMeshBuilder.ring(covered.shoulder_runs(), definition.shoulder, definition.slope)
		if ring.get_surface_count() == 2:
			ring.surface_set_material(RoadMeshBuilder.RING_SHOULDER_SURFACE, RoadMeshBuilder.shoulder_material(definition))
			ring.surface_set_material(RoadMeshBuilder.RING_SLOPE_SURFACE, RoadMeshBuilder.material(definition.slope))
		RoadWay3D.show_mesh(shoulder, ring)
	return view

func get_patch_mesh() -> MeshInstance3D:
	return $PatchMesh

func get_shoulder_mesh() -> MeshInstance3D:
	return $ShoulderMesh

## The fan from `centre` to the closed `outline` (counter-clockwise seen from above, as
## RoadCrossing.outline() gives it), normals up, with `texture` laid out like on the road in `frame`
## (RoadCrossing.texture_frame()), `width` its drivable width: see uv_at(). For a directional texture
## each triangle is cut along the road's two edge lines, so the texture can be mirrored beyond them.
## Godot draws clockwise triangles as front faces, so each triangle runs centre, next, previous; the
## cut pieces keep that order.
## Along each of `skirt_edges` ([from, to] pairs, RoadCrossing.skirt_edges()) a vertical strip
## SKIRT_DEPTH deep, facing outwards. The collision (RoadMeshBuilder.COLLISION_FACES_META) is the
## fan only, so wheels rolling onto the patch don't bump into the skirt.
static func build_mesh(centre: Vector3, outline: Array[Vector3], frame: Dictionary, texture: RoadTexture, width: float,
		skirt_edges: Array[Array] = []) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	if outline.size() < 3 or frame.is_empty():
		return tool.commit()
	var fan := PackedVector3Array()
	var origin: Vector3 = frame.origin
	var side: Vector3 = (frame.forward as Vector3).cross(Vector3.UP).normalized()
	var half: float = width / 2.0
	for index: int in outline.size():
		var triangle: Array[Vector3] = [centre, outline[(index + 1) % outline.size()], outline[index]]
		var pieces: Array = [triangle]
		if texture.directional:
			pieces = [
				_clip(triangle, origin, side, -half, false),
				_clip(_clip(triangle, origin, side, -half, true), origin, side, half, false),
				_clip(triangle, origin, side, half, true),
			]
		for piece: Array[Vector3] in pieces:
			# Each piece is convex: a fan from its first point, in the same turning order.
			for corner: int in range(1, piece.size() - 1):
				for point: Vector3 in [piece[0], piece[corner], piece[corner + 1]]:
					tool.set_normal(Vector3.UP)
					tool.set_uv(uv_at(point, frame, texture, width))
					# No roadway edge on a patch: the edge blend shader leaves it as plain road.
					tool.set_uv2(Vector2(RoadMeshBuilder.NO_EDGE, RoadMeshBuilder.NO_EDGE))
					tool.add_vertex(point)
					fan.append(point)
	for edge: Array in skirt_edges:
		_add_skirt(tool, edge[0], edge[1], centre, frame, texture, width)
	tool.generate_tangents()
	var mesh: ArrayMesh = tool.commit()
	mesh.set_meta(RoadMeshBuilder.COLLISION_FACES_META, fan)
	return mesh

## How far the skirt hangs below the patch edge, in metres: past the roads' surface (RoadCrossing.LIFT
## below the edge), with some margin for the road meshes' sampling between their sections.
const SKIRT_DEPTH: float = 0.08

## Two triangles from the edge `a`→`b` straight down SKIRT_DEPTH, front face away from `centre`.
## Normals point up like the patch, so the strip is lit like the road surface it continues and
## doesn't stand out as a darker or brighter line; texture as on the patch right above.
static func _add_skirt(tool: SurfaceTool, a: Vector3, b: Vector3, centre: Vector3, frame: Dictionary,
		texture: RoadTexture, width: float) -> void:
	var drop := Vector3.DOWN * SKIRT_DEPTH
	var outward: Vector3 = (a + b) / 2.0 - centre
	outward.y = 0.0
	for triangle: Array in [[a, b, b + drop], [a, b + drop, a + drop]]:
		# Godot's front face is clockwise seen from the front, where (q - p) × (r - p) points away
		# from the viewer; turn the triangle round if it would face inwards.
		if (triangle[1] - triangle[0]).cross(triangle[2] - triangle[0]).dot(outward) > 0.0:
			triangle = [triangle[0], triangle[2], triangle[1]]
		for point: Vector3 in triangle:
			tool.set_normal(Vector3.UP)
			# Straight below the edge: the same texture spot as the edge itself.
			tool.set_uv(uv_at(point, frame, texture, width))
			tool.set_uv2(Vector2(RoadMeshBuilder.NO_EDGE, RoadMeshBuilder.NO_EDGE))
			tool.add_vertex(point)

## The texture coordinate at `point` for the road in `frame` (RoadCrossing.texture_frame()), `width`
## its drivable width: what RoadMeshBuilder.build() gives the road there, measured as if the road ran
## straight on from the frame's origin. v from the road's texture position (RoadData.texture_at()); u
## across from its left edge, from the right one if its texture runs reversed. A directional texture
## (once across the roadway) is mirrored beyond the edges: u -0.3 becomes 0.3, u 1.3 becomes 0.7.
static func uv_at(point: Vector3, frame: Dictionary, texture: RoadTexture, width: float) -> Vector2:
	var road: RoadData = frame.road
	var offset: Vector3 = point - (frame.origin as Vector3)
	var forward: Vector3 = frame.forward
	var side: Vector3 = forward.cross(Vector3.UP).normalized()
	var along: float = float(frame.distance) + offset.dot(forward)
	var measured: float = offset.dot(side) + width / 2.0
	if road.texture_reversed:
		measured = width - measured
	var v: float = road.texture_at(along) / texture.metres.y
	if not texture.directional:
		return Vector2(measured / texture.metres.x, v)
	var u: float = measured / width
	if u < 0.0:
		u = -u
	elif u > 1.0:
		u = 2.0 - u
	return Vector2(u, v)

## The part of the convex polygon `points` on one side of the line `limit` metres along `side` from
## `origin` (in plan view): beyond it with `beyond`, else before it. Points keep their order; where an
## edge crosses the line a point is put in, its height taken along the edge. Empty if nothing is left.
static func _clip(points: Array[Vector3], origin: Vector3, side: Vector3, limit: float, beyond: bool) -> Array[Vector3]:
	var kept: Array[Vector3] = []
	for index: int in points.size():
		var a: Vector3 = points[index]
		var b: Vector3 = points[(index + 1) % points.size()]
		var to_a: float = (a - origin).dot(side) - limit
		var to_b: float = (b - origin).dot(side) - limit
		if not beyond:
			to_a = -to_a
			to_b = -to_b
		if to_a >= 0.0:
			kept.append(a)
		if (to_a >= 0.0) != (to_b >= 0.0):
			kept.append(a.lerp(b, to_a / (to_a - to_b)))
	return kept if kept.size() >= 3 else ([] as Array[Vector3])
