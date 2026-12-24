## Fences and walls stand on the ground (GroundCurve). On a real terrain: see ground_path.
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
	for method: String in ["test_hill_between_points", "test_curved_section", "test_missing_ground", "test_split", "test_short_curves"]:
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

func test_split() -> bool:
	var line := Curve3D.new()
	for x: int in range(11):
		line.add_point(Vector3(x, 0, 0))
	check(is_equal_approx(GroundCurve.length_of(line), 10.0), "The length is measured from point to point")
	check(GroundCurve.split(line, []).size() == 1, "Without cuts it stays one piece")
	# Between two points, on a point, and twice within one section.
	var pieces: Array[Curve3D] = GroundCurve.split(line, [2.5, 4.0, 7.2, 7.8])
	check(pieces.size() == 5, "Four cuts make five pieces: %d" % pieces.size())
	var ends: Array[float] = [0.0, 2.5, 4.0, 7.2, 7.8, 10.0]
	for index: int in range(mini(pieces.size(), 5)):
		var piece: Curve3D = pieces[index]
		var first: float = piece.get_point_position(0).x
		var last: float = piece.get_point_position(piece.point_count - 1).x
		check(absf(first - ends[index]) < 0.001 and absf(last - ends[index + 1]) < 0.001, "Piece %d runs from %f to %f" % [index, first, last])
		check(absf(GroundCurve.length_of(piece) - (last - first)) < 0.001, "Piece %d has no detours" % index)
	check(pieces[1].point_count == 3, "No point is doubled at a cut: %d" % pieces[1].point_count)
	return true

func test_short_curves() -> bool:
	check(GroundCurve.follow(null, _hill).point_count == 0, "No curve gives an empty one")
	check(GroundCurve.follow(Curve3D.new(), _hill).point_count == 0, "An empty curve stays empty")
	var single := Curve3D.new()
	single.add_point(Vector3(3, 0, 0))
	check(GroundCurve.follow(single, _hill).point_count == 1, "A single point stays a single point")
	return true
