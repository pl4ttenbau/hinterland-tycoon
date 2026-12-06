extends RefCounted
## Road mesh builder (RoadMeshBuilder): cross-section, texture coordinates, trims, curves, face
## direction and materials.
##
## Fixture: a 5.5 m wide road with its surface 0.18 m above the curve, like rural_road. The shoulder
## top reaches 0.5 m beyond the roadway edge (3.25 m from the centre), 0.05 m lower; the slope another
## 1.0 m out (4.25 m) and 0.6 m down (-0.47 m).

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(_scene_tree: SceneTree) -> int:
	GameTypes.ensure_initialized()
	for test: Callable in [test_straight, test_shoulders, test_trims, test_curve, test_faces_up,
			test_tiling_texture, test_for_road, test_ring, test_texture_offset, test_edge_blend]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Road mesh builder tests: %d failures" % failures)
	return 1 if failures > 0 else 0

#region Fixture
const WIDTH: float = 5.5
const HEIGHT: float = 0.18

var asphalt := RoadTexture.of("asphalt", Vector2(5.5, 11.0), true)
var grass := RoadTexture.of("grass", Vector2(1.5, 6.0), true)

## A straight curve from the origin along -z.
func straight(length: float) -> Curve3D:
	var curve := Curve3D.new()
	curve.add_point(Vector3.ZERO)
	curve.add_point(Vector3(0, 0, -length))
	return curve

func vertices(mesh: ArrayMesh, surface: int) -> PackedVector3Array:
	return mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]

func uvs(mesh: ArrayMesh, surface: int) -> PackedVector2Array:
	return mesh.surface_get_arrays(surface)[Mesh.ARRAY_TEX_UV]
#endregion

## A straight 20 m road: 21 cross-sections of two roadway points, all at road height and within the
## width; u 0 at the left edge and 1 at the right, v the distance over 11 m.
func test_straight() -> bool:
	var mesh: ArrayMesh = RoadMeshBuilder.build(straight(20.0), 0.0, 20.0, WIDTH, HEIGHT, asphalt, grass, grass)
	check(mesh.get_surface_count() == 3, "Roadway, shoulder and slope surfaces: %d" % mesh.get_surface_count())
	if mesh.get_surface_count() != 3:
		return true
	var road: PackedVector3Array = vertices(mesh, RoadMeshBuilder.ROADWAY_SURFACE)
	check(road.size() == 42, "21 sections of 2 points: %d" % road.size())
	var level: bool = true
	var inside: bool = true
	for point: Vector3 in road:
		level = level and is_equal_approx(point.y, HEIGHT)
		inside = inside and absf(point.x) <= WIDTH / 2.0 + 0.001
	check(level and inside, "The roadway lies at road height within its width")
	var road_uv: PackedVector2Array = uvs(mesh, RoadMeshBuilder.ROADWAY_SURFACE)
	var mismatch: String = ""
	for index: int in road.size():
		var expected := Vector2(0.0 if road[index].x < 0.0 else 1.0, -road[index].z / 11.0)
		# Baked curve samples are only accurate to a few millimetres.
		if mismatch.is_empty() and road_uv[index].distance_to(expected) > 0.001:
			mismatch = "at %s: uv %s, expected %s" % [road[index], road_uv[index], expected]
	check(mismatch.is_empty(), "u once across, v in 11 m steps along; %s" % mismatch)
	return true

## The shoulder tops reach 3.25 m from the centre, the slopes 4.25 m and 0.47 m below the curve, on
## both sides, each its own surface so the slope can have its own texture.
func test_shoulders() -> bool:
	var mesh: ArrayMesh = RoadMeshBuilder.build(straight(10.0), 0.0, 10.0, WIDTH, HEIGHT, asphalt, grass, grass)
	for part: Array in [[RoadMeshBuilder.SHOULDER_SURFACE, WIDTH / 2.0, 3.25, HEIGHT - 0.05, "shoulder top"],
			[RoadMeshBuilder.SLOPE_SURFACE, 3.25, 4.25, HEIGHT - 0.65, "slope"]]:
		var side: PackedVector3Array = vertices(mesh, part[0])
		var lowest: float = INF
		var left: float = 0.0
		var right: float = 0.0
		for point: Vector3 in side:
			lowest = minf(lowest, point.y)
			left = minf(left, point.x)
			right = maxf(right, point.x)
		check(is_equal_approx(lowest, part[3]), "The %s ends %.2f m below the curve: %.3f" % [part[4], part[3], lowest])
		check(is_equal_approx(left, -part[2]) and is_equal_approx(right, part[2]), "Both %ss reach %.2f m out: %.2f / %.2f" % [part[4], part[2], left, right])
		# u 0 at the inner edge on both sides, 1 at the outer (the fixture's grass is directional).
		var side_uv: PackedVector2Array = uvs(mesh, part[0])
		var from_edge: bool = true
		for index: int in side.size():
			if is_equal_approx(absf(side[index].x), part[1]):
				from_edge = from_edge and is_zero_approx(side_uv[index].x)
			elif is_equal_approx(absf(side[index].x), part[2]):
				from_edge = from_edge and is_equal_approx(side_uv[index].x, 1.0)
		check(from_edge, "The %s's u runs from 0 inside to 1 outside, on both sides" % part[4])
	# Collision: roadway and shoulder top (3.25 m out), not the slope beyond.
	var faces: PackedVector3Array = mesh.get_meta(RoadMeshBuilder.COLLISION_FACES_META, PackedVector3Array())
	var widest: float = 0.0
	for point: Vector3 in faces:
		widest = maxf(widest, absf(point.x))
	check(faces.size() == 10 * 3 * 6 and is_equal_approx(widest, 3.25),
		"Collision covers roadway and shoulder top, 3.25 m out: %d points, %.2f m" % [faces.size(), widest])
	return true

## Trimmed to 3..17 m: the mesh covers only that piece, and v keeps counting from the curve's start.
func test_trims() -> bool:
	var mesh: ArrayMesh = RoadMeshBuilder.build(straight(20.0), 3.0, 17.0, WIDTH, HEIGHT, asphalt, grass, grass)
	var road: PackedVector3Array = vertices(mesh, RoadMeshBuilder.ROADWAY_SURFACE)
	var near: float = -INF
	var far: float = INF
	for point: Vector3 in road:
		near = maxf(near, point.z)
		far = minf(far, point.z)
	check(absf(near + 3.0) < 0.01 and absf(far + 17.0) < 0.01, "Trimmed to 3..17 m: %.3f..%.3f" % [-near, -far])
	var first_v: float = uvs(mesh, RoadMeshBuilder.ROADWAY_SURFACE)[0].y
	check(is_equal_approx(first_v, 3.0 / 11.0), "v counts from the curve's start: %.3f" % first_v)
	var nothing: ArrayMesh = RoadMeshBuilder.build(straight(20.0), 10.0, 10.0, WIDTH, HEIGHT, asphalt, grass, grass)
	check(nothing.get_surface_count() == 0, "Trimmed to nothing gives an empty mesh")
	return true

## A quarter circle of radius 30 m: the roadway edges stay 2.75 m to each side of the curve.
func test_curve() -> bool:
	var curve := Curve3D.new()
	# 7.5° apart: the polyline between the points sags at most 6 cm inside the circle.
	for step: int in 13:
		var angle: float = PI / 2.0 * step / 12.0
		curve.add_point(Vector3(30.0 * cos(angle), 0, 30.0 * sin(angle)))
	var mesh: ArrayMesh = RoadMeshBuilder.build(curve, 0.0, curve.get_baked_length(), WIDTH, HEIGHT, asphalt, grass, grass)
	var radii_ok: bool = true
	for point: Vector3 in vertices(mesh, RoadMeshBuilder.ROADWAY_SURFACE):
		var radius: float = Vector2(point.x, point.z).length()
		# The curve itself is a polyline through points on the circle, so allow a little.
		radii_ok = radii_ok and (absf(radius - 27.25) < 0.15 or absf(radius - 32.75) < 0.15)
	check(radii_ok, "Roadway edges 2.75 m inside and outside the 30 m curve")
	return true

## Generated normals point up on the roadway: the triangles face the sky, whichever way the road runs.
func test_faces_up() -> bool:
	for curve: Curve3D in [straight(10.0), _reversed(straight(10.0))]:
		var mesh: ArrayMesh = RoadMeshBuilder.build(curve, 0.0, 10.0, WIDTH, HEIGHT, asphalt, grass, grass)
		var normals: PackedVector3Array = mesh.surface_get_arrays(RoadMeshBuilder.ROADWAY_SURFACE)[Mesh.ARRAY_NORMAL]
		var up: bool = not normals.is_empty()
		for normal: Vector3 in normals:
			up = up and normal.y > 0.99
		check(up, "Roadway normals point up")
	return true

func _reversed(curve: Curve3D) -> Curve3D:
	var flipped := Curve3D.new()
	for index: int in range(curve.point_count - 1, -1, -1):
		flipped.add_point(curve.get_point_position(index))
	return flipped

## A texture that is not directional repeats across the road every metres.x: 2 m tiles on 5.5 m.
func test_tiling_texture() -> bool:
	var tiles := RoadTexture.of("tiles", Vector2(2.0, 2.0), false)
	var mesh: ArrayMesh = RoadMeshBuilder.build(straight(4.0), 0.0, 4.0, WIDTH, HEIGHT, tiles, grass, grass)
	var widest: float = 0.0
	for uv: Vector2 in uvs(mesh, RoadMeshBuilder.ROADWAY_SURFACE):
		widest = maxf(widest, uv.x)
	check(is_equal_approx(widest, 2.75), "5.5 m across 2 m tiles: u up to 2.75 (%.2f)" % widest)
	return true

## for_road() uses the road type: its width and textures, its trims, and the shared materials.
func test_for_road() -> bool:
	var data := RoadData.of(1, "rural_road")
	data.add_node(RoadNode.of(0, Vector3.ZERO, data))
	data.add_node(RoadNode.of(1, Vector3(0, 0, -30), data))
	data.build_curve()
	data.end_corner_trim = 5.0
	var mesh: ArrayMesh = RoadMeshBuilder.for_road(data)
	check(mesh.get_surface_count() == 3, "A rural road gets all three surfaces")
	if mesh.get_surface_count() != 3:
		return true
	var far: float = INF
	for point: Vector3 in vertices(mesh, RoadMeshBuilder.ROADWAY_SURFACE):
		far = minf(far, point.z)
	check(absf(far + 25.0) < 0.01, "The end trim shortens the mesh to 25 m: %.2f" % -far)
	# The edge blend is on by default (project setting hinterland/roads/edge_blend).
	var road_material := mesh.surface_get_material(RoadMeshBuilder.ROADWAY_SURFACE) as ShaderMaterial
	check(road_material != null and road_material.get_shader_parameter("road_albedo") != null
		and road_material.get_shader_parameter("road_normal") != null and road_material.get_shader_parameter("road_ao") != null
		and road_material.get_shader_parameter("edge_albedo") != null and road_material.get_shader_parameter("blend_noise") != null,
		"The rural roadway blends asphalt (albedo, normal, AO) into its edge texture")
	var side_material := mesh.surface_get_material(RoadMeshBuilder.SHOULDER_SURFACE) as ShaderMaterial
	check(side_material != null and side_material.get_shader_parameter("road_albedo") == load(data.get_road_type().shoulder.map_path(RoadTexture.ALBEDO)),
		"The shoulder top blends the type's shoulder texture")
	var slope_material := mesh.surface_get_material(RoadMeshBuilder.SLOPE_SURFACE) as StandardMaterial3D
	check(slope_material != null and slope_material.resource_name == "road_%s" % data.get_road_type().slope.key, "The slope uses the type's slope texture")
	check(RoadMeshBuilder.for_road(data).surface_get_material(0) == road_material, "Roads of a type share one material")
	return true

## A junction ring along two edges of a square, counter-clockwise seen from above (+x, then -z): one
## frame per point, and six 15° steps turning outwards round the corner. A start side facing back over
## the outline is ignored; one facing outwards turns too. v runs along the shoulder's middle.
func test_ring() -> bool:
	var points: Array[Vector3] = [Vector3.ZERO, Vector3(4, 0, 0), Vector3(4, 0, -4)]
	var frames: Array[Dictionary] = RoadMeshBuilder.ring_frames(points, Vector3.ZERO, Vector3.ZERO)
	check(frames.size() == 9, "3 points and 6 turning steps: %d frames" % frames.size())
	if frames.size() == 9:
		check((frames[0].side as Vector3).is_equal_approx(Vector3.BACK) and (frames[8].side as Vector3).is_equal_approx(Vector3.RIGHT),
			"Outward is +z along the first edge, +x along the second: %s / %s" % [frames[0].side, frames[8].side])
		var expected: float = 8.0 + PI / 2.0 * 0.75
		check(absf(float(frames[8].distance) - expected) < 0.001, "Distance along the middle: %.3f, expected %.3f" % [frames[8].distance, expected])
	check(RoadMeshBuilder.ring_frames(points, Vector3.RIGHT, Vector3.ZERO).size() == 9, "A start side facing back adds nothing")
	check(RoadMeshBuilder.ring_frames(points, Vector3.LEFT, Vector3.ZERO).size() == 15, "A start side facing out turns 90° more")
	var runs: Array[Dictionary] = [{"points": points, "start_side": Vector3.ZERO, "end_side": Vector3.ZERO}]
	var mesh: ArrayMesh = RoadMeshBuilder.ring(runs, grass, grass)
	check(mesh.get_surface_count() == 2, "Shoulder top and slope surfaces")
	if mesh.get_surface_count() == 2:
		var corner_ok: bool = true
		var lowest: float = INF
		var ring_points: PackedVector3Array = vertices(mesh, RoadMeshBuilder.RING_SHOULDER_SURFACE)
		ring_points.append_array(vertices(mesh, RoadMeshBuilder.RING_SLOPE_SURFACE))
		for point: Vector3 in ring_points:
			lowest = minf(lowest, point.y)
			# Round the corner the slope's foot keeps 1.5 m from the corner point.
			if point.x > 4.01 and point.z > 0.01:
				corner_ok = corner_ok and Vector2(point.x - 4.0, point.z).length() < 1.501
		check(corner_ok and is_equal_approx(lowest, -0.65), "Round corner within 1.5 m, 0.65 m deep: %.3f" % lowest)
		check(mesh.has_meta(RoadMeshBuilder.COLLISION_FACES_META), "The ring has collision faces")
	check(RoadMeshBuilder.ring([] as Array[Dictionary], grass, grass).get_surface_count() == 0, "No runs, no mesh")
	return true

## A texture offset of 22 m reversed: v counts down from 2 at the start (22 / 11), and the roadway's u
## runs from the right edge, so it meets a neighbour drawn the other way round.
func test_texture_offset() -> bool:
	var mesh: ArrayMesh = RoadMeshBuilder.build(straight(11.0), 0.0, 11.0, WIDTH, HEIGHT, asphalt, grass, grass, 22.0, true)
	var road: PackedVector3Array = vertices(mesh, RoadMeshBuilder.ROADWAY_SURFACE)
	var road_uv: PackedVector2Array = uvs(mesh, RoadMeshBuilder.ROADWAY_SURFACE)
	var mismatch: String = ""
	for index: int in road.size():
		var expected := Vector2(1.0 if road[index].x < 0.0 else 0.0, (22.0 + road[index].z) / 11.0)
		if mismatch.is_empty() and road_uv[index].distance_to(expected) > 0.001:
			mismatch = "at %s: uv %s, expected %s" % [road[index], road_uv[index], expected]
	check(mismatch.is_empty(), "Reversed from 22 m: %s" % mismatch)
	return true

## The edge blend: UV2 holds the metres to the left and right roadway edge (0 and the width at the
## left edge, the reverse at the right), whichever way the texture runs, and on each shoulder top the
## metres to its inner and outer edge. The roadway fades into the dirt at both edges; the shoulder top
## into the dirt at its inner edge and the slope's grass at its outer one. With the project setting
## off, both fall back to the plain material.
func test_edge_blend() -> bool:
	for reversed: bool in [false, true]:
		var mesh: ArrayMesh = RoadMeshBuilder.build(straight(4.0), 0.0, 4.0, WIDTH, HEIGHT, asphalt, grass, grass, 0.0, reversed)
		var road: PackedVector3Array = vertices(mesh, RoadMeshBuilder.ROADWAY_SURFACE)
		var uv2: PackedVector2Array = mesh.surface_get_arrays(RoadMeshBuilder.ROADWAY_SURFACE)[Mesh.ARRAY_TEX_UV2]
		var edges_ok: bool = uv2.size() == road.size()
		for index: int in mini(uv2.size(), road.size()):
			var expected := Vector2(0.0, WIDTH) if road[index].x < 0.0 else Vector2(WIDTH, 0.0)
			edges_ok = edges_ok and uv2[index].is_equal_approx(expected)
		check(edges_ok, "UV2 is the distance to the left and right edge (reversed %s)" % reversed)
		# Shoulder tops: the point nearer the road is 0 m from the inner edge, the other 0 m from the outer.
		var top: PackedVector3Array = vertices(mesh, RoadMeshBuilder.SHOULDER_SURFACE)
		var top_uv2: PackedVector2Array = mesh.surface_get_arrays(RoadMeshBuilder.SHOULDER_SURFACE)[Mesh.ARRAY_TEX_UV2]
		var shoulder_ok: bool = top_uv2.size() == top.size() and not top.is_empty()
		for index: int in mini(top_uv2.size(), top.size()):
			var inner: bool = absf(absf(top[index].x) - WIDTH / 2.0) < 0.01
			var across: float = Vector2(RoadMeshBuilder.SHOULDER_WIDTH, RoadMeshBuilder.SHOULDER_DROP).length()
			var expected := Vector2(0.0, across) if inner else Vector2(across, 0.0)
			shoulder_ok = shoulder_ok and top_uv2[index].is_equal_approx(expected)
		check(shoulder_ok, "Shoulder UV2 is the distance to the inner and outer edge (reversed %s)" % reversed)
	var rural: RoadType = GameTypes.get_road_type("rural_road")
	var blend := RoadMeshBuilder.roadway_material(rural) as ShaderMaterial
	check(blend != null and blend.get_shader_parameter("outer_albedo") == blend.get_shader_parameter("edge_albedo")
		and is_equal_approx(blend.get_shader_parameter("blend_width"), RoadMeshBuilder.ROADWAY_BLEND)
		and is_equal_approx(blend.get_shader_parameter("outer_blend_width"), RoadMeshBuilder.ROADWAY_BLEND),
		"The roadway fades into the same edge texture at both edges, as wide")
	var top_blend := RoadMeshBuilder.shoulder_material(rural) as ShaderMaterial
	check(top_blend != null and top_blend.get_shader_parameter("edge_albedo") == blend.get_shader_parameter("edge_albedo")
		and top_blend.get_shader_parameter("outer_albedo") == load(rural.slope.map_path(RoadTexture.ALBEDO))
		and top_blend.get_shader_parameter("outer_tint") == rural.slope.tint
		and is_equal_approx(top_blend.get_shader_parameter("blend_width"), RoadMeshBuilder.SHOULDER_INNER_BLEND)
		and is_equal_approx(top_blend.get_shader_parameter("outer_blend_width"), RoadMeshBuilder.SHOULDER_OUTER_BLEND),
		"The shoulder top fades into the dirt at its inner edge and the slope grass at its outer edge")
	check(blend.get_shader_parameter("edge_tint") == rural.edge.tint, "The shader gets the edge texture's tint")
	check(rural.edge != null and rural.edge.key == "edge_dirt" and (blend.get_shader_parameter("edge_metres") as Vector2).is_equal_approx(Vector2.ONE),
		"The edge fades into the roadside dirt, 1 x 1 m")
	ProjectSettings.set_setting(RoadMeshBuilder.EDGE_BLEND_SETTING, false)
	RoadMeshBuilder.clear_materials()
	var plain := RoadMeshBuilder.roadway_material(rural) as StandardMaterial3D
	check(plain != null and plain == RoadMeshBuilder.material(rural.texture), "Switched off, the roadway uses the plain material")
	check(RoadMeshBuilder.shoulder_material(rural) == RoadMeshBuilder.material(rural.shoulder), "and so does the shoulder top")
	ProjectSettings.set_setting(RoadMeshBuilder.EDGE_BLEND_SETTING, true)
	RoadMeshBuilder.clear_materials()
	return true
