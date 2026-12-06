extends RefCounted
## Road crossings: where road ends stop (RoadCrossing.end_trim()), the patch outline over the middle,
## the patch view (RoadCrossing3D) and its spawning by RoadsLoader, and vehicles turning across it.
##
## Roads are rural_road: 5.5 m drivable, so a 2.75 m half width; with the 0.75 m shoulder an end's
## cross-section reaches 3.5 m to each side. Surface 0.18 m above the curve, patch 0.02 m above that.

var failures: int = 0
var tree: SceneTree

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	for test: Callable in [test_t_at_ends, test_t_through_middle, test_acute, test_outline, test_hull,
			test_patch_view, test_skirt, test_curved_mouth, test_shoulder_runs, test_shoulder_view, test_loader_spawns, test_turn_across]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Road crossing tests: %d failures" % failures)
	return 1 if failures > 0 else 0

#region Fixture
func road(num: int, points: Array[Vector3]) -> RoadData:
	var built := RoadData.of(num, "rural_road")
	for pos: Vector3 in points:
		built.add_node(RoadNode.of(built.nodes.size(), pos, built))
	built.build_curve()
	return built

## Roads 1 and 2 in line along x, meeting at (30,0,0), road 3 leaving there towards +z.
func t_at_ends() -> Array[RoadData]:
	return [
		road(1, [Vector3.ZERO, Vector3(30, 0, 0)]),
		road(2, [Vector3(30, 0, 0), Vector3(60, 0, 0)]),
		road(3, [Vector3(30, 0, 0), Vector3(30, 0, 30)]),
	]
#endregion

## A right-angled T of three ends: each end stops 3 m out, the first 0.25 m step past the other
## roads' 2.75 m half width. The side road then clears the main road's asphalt; each main road end
## clears the side road's asphalt with its shoulder on that side.
func test_t_at_ends() -> bool:
	var roads := t_at_ends()
	RoadJoints.align(roads)
	check(is_equal_approx(roads[2].start_corner_trim, 3.0), "The side road stops 3 m out: %.2f" % roads[2].start_corner_trim)
	check(is_equal_approx(roads[0].end_corner_trim, 3.0) and is_equal_approx(roads[1].start_corner_trim, 3.0),
		"The main road ends stop 3 m out: %.2f / %.2f" % [roads[0].end_corner_trim, roads[1].start_corner_trim])
	check(roads[0].start_corner_trim == 0.0 and roads[2].end_corner_trim == 0.0, "Free ends draw to the end")
	return true

## A side road ending at the middle of a main road: only the side road stops short; the main road
## passes through whole and the patch lies on it.
func test_t_through_middle() -> bool:
	var main := road(1, [Vector3.ZERO, Vector3(30, 0, 0), Vector3(60, 0, 0)])
	var side := road(2, [Vector3(30, 0, 0), Vector3(30, 0, 30)])
	var roads: Array[RoadData] = [main, side]
	RoadJoints.align(roads)
	check(is_equal_approx(side.start_corner_trim, 3.0), "The side road stops at the main road's edge: %.2f" % side.start_corner_trim)
	check(not main.has_corner_trims(), "The main road passes through whole")
	check(RoadJoints.crossings(roads).size() == 1, "It is one crossing")
	return true

## A third road leaving 30° off the main road: its strip overlaps the main road much further out, so
## it stops much further out than at a right angle.
func test_acute() -> bool:
	var slant := Vector3(cos(deg_to_rad(30.0)), 0, sin(deg_to_rad(30.0)))
	var roads: Array[RoadData] = [
		road(1, [Vector3.ZERO, Vector3(40, 0, 0)]),
		road(2, [Vector3(40, 0, 0), Vector3(80, 0, 0)]),
		road(3, [Vector3(40, 0, 0), Vector3(40, 0, 0) + slant * 40.0]),
	]
	RoadJoints.align(roads)
	# Clear of the main road once 3.5 m·cos 30° + 2.75 m ≤ t·sin 30°: t ≥ 11.6 m.
	check(roads[2].start_corner_trim > 11.0 and roads[2].start_corner_trim < 12.5, "The slanted road stops about 11.6 m out: %.2f" % roads[2].start_corner_trim)
	return true

## The outline holds each end's two edge points where it stops, at the surface height plus the lift.
func test_outline() -> bool:
	var roads := t_at_ends()
	RoadJoints.align(roads)
	var crossings: Array[RoadCrossing] = RoadJoints.crossings(roads)
	if crossings.size() != 1:
		check(false, "One crossing")
		return true
	var outline: Array[Vector3] = crossings[0].outline()
	var expected: Array[Vector3] = [Vector3(27, 0.2, -2.75), Vector3(27, 0.2, 2.75), Vector3(33, 0.2, -2.75), Vector3(33, 0.2, 2.75),
		Vector3(27.25, 0.2, 3), Vector3(32.75, 0.2, 3)]
	for point: Vector3 in expected:
		var found: bool = false
		for corner: Vector3 in outline:
			found = found or corner.distance_to(point) < 0.05
		check(found, "The outline has the edge point %s: %s" % [point, outline])
	check(outline.size() == 6, "Six outline points for three ends: %d" % outline.size())
	check(crossings[0].centre().is_equal_approx(Vector3(30, 0.2, 0)), "The centre is the node at the patch height: %s" % crossings[0].centre())
	check(crossings[0].widest_road() != null, "The crossing names a road to look like")
	return true

## The convex hull drops inner points and runs counter-clockwise seen from above.
func test_hull() -> bool:
	var square: Array[Vector3] = [Vector3(0, 0, 0), Vector3(4, 0, 0), Vector3(4, 0, 4), Vector3(0, 0, 4), Vector3(2, 0, 2), Vector3(1, 0, 3)]
	var hull: Array[Vector3] = RoadCrossing.convex_hull(square)
	check(hull.size() == 4 and not hull.has(Vector3(2, 0, 2)), "The hull is the four corners: %s" % [hull])
	var turns_ok: bool = true
	for index: int in hull.size():
		var a: Vector3 = hull[index]
		var b: Vector3 = hull[(index + 1) % hull.size()]
		var c: Vector3 = hull[(index + 2) % hull.size()]
		turns_ok = turns_ok and (b - a).cross(c - a).y > 0.0
	check(turns_ok, "The hull turns counter-clockwise seen from above (cross product up)")
	return true

## The patch: a fan over the outline, facing up for Godot (clockwise seen from above, so the
## geometric cross product points down), the main road's texture continued over it, with collision.
func test_patch_view() -> bool:
	var roads := t_at_ends()
	RoadJoints.align(roads)
	var look: RoadWay3D = RoadWay3D.of(roads[0])
	tree.root.add_child(look)
	var crossing: RoadCrossing = RoadJoints.crossings(roads)[0]
	var view: RoadCrossing3D = RoadCrossing3D.of(crossing, look)
	tree.root.add_child(view)
	var mesh: ArrayMesh = view.get_patch_mesh().mesh
	check(mesh != null and mesh.get_surface_count() == 1, "The patch has a mesh")
	if mesh != null and mesh.get_surface_count() == 1:
		var arrays: Array = mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		# Unindexed (SurfaceTool without index()): the index entry is null, not an empty array.
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var corners: Array[Vector3] = []
		if indices.is_empty():
			corners.assign(Array(vertices))
		else:
			for index: int in indices:
				corners.append(vertices[index])
		# Cut along the road edges the triangles are more, but they cover exactly the outline.
		var covered: float = 0.0
		for triangle: int in corners.size() / 3:
			var a: Vector3 = corners[triangle * 3]
			covered += absf((corners[triangle * 3 + 1] - a).cross(corners[triangle * 3 + 2] - a).y) / 2.0
		var outline: Array[Vector3] = crossing.outline()
		var area: float = 0.0
		for index: int in outline.size():
			var p: Vector3 = outline[index]
			var q: Vector3 = outline[(index + 1) % outline.size()]
			area += (p.x * q.z - q.x * p.z) / 2.0
		check(absf(covered - absf(area)) < 0.01, "The triangles cover the outline: %.2f of %.2f m²" % [covered, absf(area)])
		var facing_up: bool = true
		for triangle: int in corners.size() / 3:
			var a: Vector3 = corners[triangle * 3]
			facing_up = facing_up and (corners[triangle * 3 + 1] - a).cross(corners[triangle * 3 + 2] - a).y <= 0.0
		check(facing_up, "Every triangle is clockwise seen from above, Godot's front face")
		# The main road's texture continued: both main roads run +x from x 0 and x 30 (each starts its
		# own texture, crossings don't chain), u across from z -2.75 (rural asphalt: 5.5 x 11 m,
		# directional), mirrored beyond the edges.
		var frame: Dictionary = crossing.texture_frame()
		check(frame.road == roads[0] or frame.road == roads[1], "The texture comes from a main road: %s" % [frame.road])
		var start_x: float = 0.0 if frame.road == roads[0] else 30.0
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var mismatch: String = ""
		for index: int in uvs.size():
			var point: Vector3 = vertices[index]
			var u: float = (point.z + 2.75) / 5.5
			u = -u if u < 0.0 else (2.0 - u if u > 1.0 else u)
			var expected := Vector2(u, (point.x - start_x) / 11.0)
			if mismatch.is_empty() and uvs[index].distance_to(expected) > 0.001:
				mismatch = "at %s: uv %s, expected %s" % [point, uvs[index], expected]
		check(uvs.size() == vertices.size() and mismatch.is_empty(), "UVs continue the main road, mirrored beyond its edges: %s" % mismatch)
		var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var no_edge: bool = uv2.size() == vertices.size()
		for value: Vector2 in uv2:
			no_edge = no_edge and value.x >= RoadMeshBuilder.NO_EDGE
		check(no_edge, "The patch has no roadway edge, so the edge blend leaves it alone")
	var body: StaticBody3D = view.get_node("PatchMesh/Body")
	check(body != null and (body.get_child(0) as CollisionShape3D).shape != null, "The patch has collision")
	check(body.collision_layer & CollisionLayers.WORLD != 0, "The patch is on the World layer, like the roads")
	check(view.get_patch_mesh().mesh.surface_get_material(0) == look.get_road_mesh().mesh.surface_get_material(RoadMeshBuilder.ROADWAY_SURFACE),
		"The patch uses the road's roadway material")
	view.free()
	look.free()
	return true

## The T's patch lies LIFT above its three road ends; across each mouth a skirt hangs from the patch
## edge to below the road surface (no dark slit seen from the road), facing away from the crossing,
## and stays out of the collision. The open sides (where the shoulder ring goes) get none.
func test_skirt() -> bool:
	var roads := t_at_ends()
	RoadJoints.align(roads)
	var look: RoadWay3D = RoadWay3D.of(roads[0])
	tree.root.add_child(look)
	var crossing: RoadCrossing = RoadJoints.crossings(roads)[0]
	var edges: Array[Array] = crossing.skirt_edges()
	check(edges.size() == 3, "One skirt edge per road mouth: %d" % edges.size())
	var view: RoadCrossing3D = RoadCrossing3D.of(crossing, look)
	tree.root.add_child(view)
	var mesh: ArrayMesh = view.get_patch_mesh().mesh
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var road_surface: float = RoadCrossing.surface_height(roads[0])
	var lowest: float = INF
	var outward_faces: bool = true
	var skirt_triangles: int = 0
	for triangle: int in vertices.size() / 3:
		var a: Vector3 = vertices[triangle * 3]
		var normal: Vector3 = (vertices[triangle * 3 + 1] - a).cross(vertices[triangle * 3 + 2] - a)
		# Clipping the fan along the road edges leaves some zero-area slivers: neither fan nor skirt.
		if normal.length() < 0.0001 or absf(normal.normalized().y) > 0.01:
			continue
		skirt_triangles += 1
		var middle: Vector3 = (a + vertices[triangle * 3 + 1] + vertices[triangle * 3 + 2]) / 3.0 - crossing.centre()
		middle.y = 0.0
		# Front face clockwise: the cross product points away from the viewer, so inwards.
		outward_faces = outward_faces and normal.dot(middle) < 0.0
		for corner: int in 3:
			lowest = minf(lowest, vertices[triangle * 3 + corner].y)
	check(skirt_triangles == 6, "Two upright triangles per mouth: %d" % skirt_triangles)
	check(outward_faces, "Every skirt triangle faces away from the crossing")
	check(lowest < road_surface - 0.01, "The skirt reaches below the road surface: %.3f vs %.3f" % [lowest, road_surface])
	var faces: PackedVector3Array = mesh.get_meta(RoadMeshBuilder.COLLISION_FACES_META, PackedVector3Array())
	var flat_collision: bool = not faces.is_empty()
	for point: Vector3 in faces:
		flat_collision = flat_collision and point.y > road_surface
	check(flat_collision, "The collision is the fan only, without the skirt")
	view.free()
	look.free()
	return true

## A side road that curves just before the crossing: the road mesh's cut end lies on or inside the
## patch outline, so there is no wedge-shaped gap between them. Measured over the last metres, the
## road's direction differs from the one at its cut, which used to open that gap.
func test_curved_mouth() -> bool:
	var roads: Array[RoadData] = [
		road(1, [Vector3.ZERO, Vector3(30, 0, 0)]),
		road(2, [Vector3(30, 0, 0), Vector3(60, 0, 0)]),
		road(3, [Vector3(30, 0, 0), Vector3(30, 0, 6), Vector3(42, 0, 18), Vector3(60, 0, 24)]),
	]
	RoadJoints.align(roads)
	var crossings: Array[RoadCrossing] = RoadJoints.crossings(roads)
	check(crossings.size() == 1, "One crossing")
	if crossings.size() != 1:
		return true
	var outline: Array[Vector3] = crossings[0].outline()
	# The road mesh's cut end: the roadway corners of its first cross-section, from the same
	# RoadMeshBuilder.sections() the mesh is swept along. Not the mesh's first vertices: generating
	# normals and tangents reorders them, so those can be two points on the same edge.
	var curve: Curve3D = roads[2].ensure_curve()
	var first: Dictionary = RoadMeshBuilder.sections(curve, roads[2].start_corner_trim,
		curve.get_baked_length() - roads[2].end_corner_trim)[0]
	var half: float = RoadJoints.half_width(roads[2])
	var cut: Array[Vector3] = [first.origin - first.side * half, first.origin + first.side * half]
	# No gap: the whole cut edge (both corners and its middle) lies on or inside the patch outline.
	# A corner may lie inside rather than on it, where the convex outline reaches past the road.
	for corner: Vector3 in [cut[0], cut[1], (cut[0] + cut[1]) / 2.0]:
		var outside: float = 0.0
		for index: int in outline.size():
			var a: Vector3 = outline[index]
			var b: Vector3 = outline[(index + 1) % outline.size()]
			# How far the corner lies outside this edge (counter-clockwise outline: inside is left).
			outside = maxf(outside, -RoadCrossing._turn(a, b, corner) / Vector2(b.x - a.x, b.z - a.z).length())
		check(outside < 0.01, "The patch covers the curved road's cut at %s: %.3f m outside" % [corner, outside])
	return true

## The ring runs where no road continues: along the T's far side between the two main road ends, and
## the two small corner edges between the main road and the side road. Never across a road's mouth.
## At a side road ending in the middle of a passing road, every edge has a road beyond it: no ring.
func test_shoulder_runs() -> bool:
	var roads := t_at_ends()
	RoadJoints.align(roads)
	var runs: Array[Dictionary] = RoadJoints.crossings(roads)[0].shoulder_runs()
	check(runs.size() == 3, "Three runs: the far side and two corners: %s" % [runs])
	var far: Dictionary = {}
	for run: Dictionary in runs:
		var points: Array[Vector3] = run.points
		if points.size() == 2 and absf(points[0].z + 2.75) < 0.01 and absf(points[1].z + 2.75) < 0.01:
			far = run
	check(not far.is_empty(), "One run along the far side: %s" % [runs])
	if not far.is_empty():
		var ends: Array[float] = [far.points[0].x, far.points[1].x]
		check(absf(ends[0] - 33.0) < 0.01 and absf(ends[1] - 27.0) < 0.01, "It runs from road 2's end to road 1's, counter-clockwise: %s" % [ends])
		check((far.start_side as Vector3).is_equal_approx(Vector3.FORWARD) and (far.end_side as Vector3).is_equal_approx(Vector3.FORWARD),
			"Both its ends meet a road's -z side: %s / %s" % [far.start_side, far.end_side])
	var main := road(1, [Vector3.ZERO, Vector3(30, 0, 0), Vector3(60, 0, 0)])
	var side := road(2, [Vector3(30, 0, 0), Vector3(30, 0, 30)])
	var through: Array[RoadData] = [main, side]
	RoadJoints.align(through)
	check(RoadJoints.crossings(through)[0].shoulder_runs().is_empty(), "A T on a passing road needs no ring")
	return true

## The view's ring: the shoulder texture, 1.5 m out and 0.65 m down beyond the far side, with
## collision, and nothing on the three roadways leading away.
func test_shoulder_view() -> bool:
	var roads := t_at_ends()
	RoadJoints.align(roads)
	var look: RoadWay3D = RoadWay3D.of(roads[0])
	tree.root.add_child(look)
	var view: RoadCrossing3D = RoadCrossing3D.of(RoadJoints.crossings(roads)[0], look)
	tree.root.add_child(view)
	var mesh: ArrayMesh = view.get_shoulder_mesh().mesh
	check(mesh != null and mesh.get_surface_count() == 2, "The ring has shoulder top and slope")
	if mesh != null and mesh.get_surface_count() == 2:
		var material := mesh.surface_get_material(RoadMeshBuilder.RING_SHOULDER_SURFACE)
		check(material != null and material == RoadMeshBuilder.shoulder_material(roads[0].get_road_type()),
			"The ring uses the shoulder top material")
		var uv2: PackedVector2Array = mesh.surface_get_arrays(RoadMeshBuilder.RING_SHOULDER_SURFACE)[Mesh.ARRAY_TEX_UV2]
		# Every point lies on the inner edge (0 m from it, the shoulder's width from the outer) or the
		# outer one; in any order, as generating normals reorders the vertices.
		var width: float = Vector2(RoadMeshBuilder.SHOULDER_WIDTH, RoadMeshBuilder.SHOULDER_DROP).length()
		var edges_ok: bool = not uv2.is_empty()
		for value: Vector2 in uv2:
			edges_ok = edges_ok and (value.is_equal_approx(Vector2(0.0, width)) or value.is_equal_approx(Vector2(width, 0.0)))
		check(edges_ok, "The ring's UV2 is the distance to its inner and outer edge")
		var slope := mesh.surface_get_material(RoadMeshBuilder.RING_SLOPE_SURFACE) as StandardMaterial3D
		check(slope != null and slope.resource_name == "road_%s" % roads[0].get_road_type().slope.key, "and the slope texture")
		var points: PackedVector3Array = mesh.surface_get_arrays(RoadMeshBuilder.RING_SHOULDER_SURFACE)[Mesh.ARRAY_VERTEX]
		points.append_array(mesh.surface_get_arrays(RoadMeshBuilder.RING_SLOPE_SURFACE)[Mesh.ARRAY_VERTEX])
		var furthest: float = 0.0
		var lowest: float = INF
		var on_roadway: Array[Vector3] = []
		for point: Vector3 in points:
			furthest = minf(furthest, point.z)
			lowest = minf(lowest, point.y)
			var on_main: bool = absf(point.z) < 2.74 and (point.x < 26.99 or point.x > 33.01)
			var on_side: bool = point.z > 3.01 and absf(point.x - 30.0) < 2.74
			if on_main or on_side:
				on_roadway.append(point)
		check(absf(furthest + 4.25) < 0.01, "The ring reaches 1.5 m beyond the far side: %.2f" % furthest)
		check(absf(lowest - (0.2 - 0.65)) < 0.01, "It slopes 0.65 m down: %.2f" % lowest)
		check(on_roadway.is_empty(), "Nothing on the roadways leading away: %s" % [on_roadway])
	var body: StaticBody3D = view.get_node("ShoulderMesh/Body")
	check(body != null and (body.get_child(0) as CollisionShape3D).shape != null, "The ring has collision")
	view.free()
	look.free()
	return true

## RoadsLoader spawns one patch per crossing after the roads, and replaces them on a network change.
func test_loader_spawns() -> bool:
	var loader := RoadsLoader.new()
	tree.root.add_child(loader)
	for built: RoadData in t_at_ends():
		loader.storage.add(built)
	loader._align_joints()
	loader.spawn_roads()
	check(loader.get_crossing_views().size() == 1 and loader.get_corner_views().is_empty(), "One patch, no corner pieces")
	var first: RoadCrossing3D = loader.get_crossing_views()[0] if loader.get_crossing_views().size() == 1 else null
	loader.network_changed.emit()
	check(loader.get_crossing_views().size() == 1 and loader.get_crossing_views()[0] != first, "A network change replaces the patch")
	check(first == null or first.is_queued_for_deletion(), "The old patch goes")
	loader.free()
	return true

## A vehicle turning from road 1 into road 3 at the T drives a rounded line across the patch.
func test_turn_across() -> bool:
	var roads := t_at_ends()
	RoadJoints.align(roads)
	var from_view: RoadWay3D = RoadWay3D.of(roads[0])
	var to_view: RoadWay3D = RoadWay3D.of(roads[2])
	tree.root.add_child(from_view)
	tree.root.add_child(to_view)
	var route := RoadVehicleRoute.new()
	var segments: Array[Dictionary] = [
		{"path": from_view.get_path_3d(), "from": 0.0, "to": roads[0].length()},
		{"path": to_view.get_path_3d(), "from": 0.0, "to": roads[2].length()},
	]
	check(route.assign_segments(segments), "The turn is built")
	var node := Vector3(30, 0, 0)
	var nearest: float = route.curve.sample_baked(route.curve.get_closest_offset(node)).distance_to(node)
	check(nearest > 0.5, "The turn cuts across the patch instead of through the node: %.2f m off it" % nearest)
	check(route.curve.get_closest_point(Vector3(27, 0, 0)).distance_to(Vector3(27, 0, 0)) < 0.1
		and route.curve.get_closest_point(Vector3(30, 0, 3)).distance_to(Vector3(30, 0, 3)) < 0.1, "It runs from where road 1 stops to where road 3 stops")
	from_view.free()
	to_view.free()
	return true
