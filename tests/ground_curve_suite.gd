## Fences and walls stand on the ground (GroundCurve, DecoSpline3D.follow_ground).
## godot --headless --path . --script res://tests/ground_curve_test.gd -- --no-mcp
extends Node

var failures: int = 0
var checks: int = 0

func _ready() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	get_tree().create_timer(30.0).timeout.connect(func() -> void: get_tree().quit(1))
	for method: String in ["test_hill_between_points", "test_curved_section", "test_missing_ground", "test_short_curves", "test_deco_spline_on_terrain"]:
		check(call(method) == true, method + " completes without a runtime error")
	print("Ground curve tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

## A hill along X, steepest slope about 1:3.
func _hill(point: Vector3) -> float:
	return 5.0 + 3.0 * sin(point.x * 0.1)

func _check_on_hill(curve: Curve3D, what: String) -> void:
	var worst: float = 0.0
	for offset: float in range(0, floori(curve.get_baked_length())):
		var point: Vector3 = curve.sample_baked(offset)
		worst = maxf(worst, absf(point.y - _hill(point)))
	check(worst < 0.05, "%s stays on the ground between its points (off by %f m)" % [what, worst])

func test_hill_between_points() -> bool:
	var source := Curve3D.new()
	for point: Vector3 in [Vector3(0, 40, 0), Vector3(25, 40, 0), Vector3(25, 40, 13.5)]:
		source.add_point(point)
	var result: Curve3D = GroundCurve.follow(source, _hill)
	check(result.point_count == 25 + 14 + 1, "One point per metre at most, none doubled: %d" % result.point_count)
	check(result.get_point_position(25).is_equal_approx(Vector3(25, _hill(Vector3(25, 0, 0)), 0)), "The authored corner is kept")
	_check_on_hill(result, "A straight line")
	check(source.point_count == 3 and source.get_point_position(1).y == 40.0, "The source curve is left alone")
	return true

func test_curved_section() -> bool:
	var source := Curve3D.new()
	source.add_point(Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, 12))
	source.add_point(Vector3(30, 0, 0), Vector3(0, 0, 12))
	var result: Curve3D = GroundCurve.follow(source, _hill)
	var middle: Vector3 = source.sample(0, 0.5)
	var closest: Vector3 = result.get_closest_point(Vector3(middle.x, _hill(middle), middle.z))
	check(Vector2(closest.x, closest.z).distance_to(Vector2(middle.x, middle.z)) < 0.05, "The bend made by the handles is kept")
	_check_on_hill(result, "A bent line")
	return true

func test_missing_ground() -> bool:
	var source := Curve3D.new()
	source.add_point(Vector3(0, 7, 0))
	source.add_point(Vector3(10, 7, 0))
	var hole := func(point: Vector3) -> float: return NAN if point.x > 5.5 else 2.0
	var result: Curve3D = GroundCurve.follow(source, hole)
	check(result.get_point_position(0).y == 2.0, "On the terrain the ground counts")
	check(result.get_point_position(10).y == 7.0, "Without terrain the authored height counts")
	return true

func test_short_curves() -> bool:
	check(GroundCurve.follow(null, _hill).point_count == 0, "No curve gives an empty one")
	check(GroundCurve.follow(Curve3D.new(), _hill).point_count == 0, "An empty curve stays empty")
	var single := Curve3D.new()
	single.add_point(Vector3(3, 0, 0))
	check(GroundCurve.follow(single, _hill).point_count == 1, "A single point stays a single point")
	return true

## The real fence scene on a real terrain, as DecoSpawner does it. The ramp rises 1 m per 10 m along X.
func test_deco_spline_on_terrain() -> bool:
	var previous_world: WorldMapScene = GlobalState.world_container
	var world := WorldMapScene.new()
	var terrain := Terrain3D.new()
	terrain.vertex_spacing = 10.0
	world.add_child(terrain)
	world.terrain = terrain
	get_tree().root.add_child(world)
	var image := Image.create(256, 256, false, Image.FORMAT_RF)
	for x: int in range(256):
		image.fill_rect(Rect2i(x, 0, 1, 256), Color(x, 0, 0, 1))
	terrain.data.import_images([image, null, null], Vector3.ZERO, 0.0, 1.0)

	var data := DecoSplineData.from_dict({"type": "rural_wood_fence_1",
		"points": [{"pos": [20.0, 30.0, 40.0]}, {"pos": [60.0, 30.0, 40.0]}]})
	var fence: DecoSpline3D = data.spawn()
	fence.follow_ground(world.get_height_at)
	world.add_child(fence)
	var shown: Curve3D = fence.get_node("PathMesh3D/Path3D").curve
	check(shown.point_count == 41, "The fence got its ground points: %d" % shown.point_count)
	check(absf(shown.sample_baked(15.0).y - 3.5) < 0.1, "The fence stands on the ramp: %f" % shown.sample_baked(15.0).y)
	check(data.points[0].y == 30.0, "The map data is not changed")
	world.free()
	GlobalState.world_container = previous_world
	return true
