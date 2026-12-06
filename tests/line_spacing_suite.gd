extends RefCounted
## Spacing a line's vehicles out (lines plan step 4): LineSpacing's gap, waits and lap measurement,
## and the plan executor holding at a stop between serving it and leaving.
##
## The executor runs as FakeExecutor: a vehicle that is at every point at once and works at the points
## listed in `serviced`, on a fixed line, so one tick serves, holds or leaves. Time is LineSpacing.test_now.

## An executor whose vehicle reaches every point instantly and works (with nothing to do) at the
## points in `serviced`; its line is `line`, shared by `line_size` vehicles.
class FakeExecutor extends AbstractRoutePlanExecutor:
	var plan: RoutePlan
	var line: TransitLine
	var line_size: int = 1
	var serviced: Array[int] = []

	func _plan_of(_vehicle: Node) -> RoutePlan:
		return plan

	func _validate_start(_vehicle: Node, _plan_to_check: RoutePlan) -> String:
		return ""

	func _reach_point(_vehicle: Node, _point: RoutePoint) -> Reach:
		return Reach.AT_POINT

	func _service(_vehicle: Node, _index: int) -> StopServiceRules.Service:
		return StopServiceRules.Service.new()

	func _has_service(_vehicle: Node, index: int) -> bool:
		return serviced.has(index)

	func _register_transit(_vehicle: Node) -> void:
		pass

	func _unregister_transit(_vehicle: Node) -> void:
		pass

	func _line_of(_vehicle: Node) -> TransitLine:
		return line

	func _line_size(_line: TransitLine) -> int:
		return line_size

var failures: int = 0
var tree: SceneTree

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	for test: Callable in [test_gap, test_record_departure, test_staggered_start, test_holds_only_where_working, test_own_route,
			test_game_clock_time]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	LineSpacing.test_now = -1.0
	print("Line spacing tests: %d failures" % failures)
	return 1 if failures > 0 else 0

## Without test_now, spacing runs on the session's game clock (economy plan 1c): its world seconds,
## which stand still while the world is paused; without a clock, on real time.
func test_game_clock_time() -> bool:
	LineSpacing.test_now = -1.0
	var before: GameClock = Managers.clock
	var clock := GameClock.new()
	Managers.clock = clock
	clock.advance(42.5)
	check(is_equal_approx(LineSpacing.now(), 42.5), "Spacing time is the clock's world seconds: %.2f" % LineSpacing.now())
	clock.advance(10.0)
	check(is_equal_approx(LineSpacing.now(), 52.5), "and moves on with the clock: %.2f" % LineSpacing.now())
	Managers.clock = null
	var real: float = Time.get_ticks_msec() / 1000.0
	check(absf(LineSpacing.now() - real) < 1.0, "Without a clock, real time: %.2f vs %.2f" % [LineSpacing.now(), real])
	Managers.clock = before
	clock.free()
	return true

#region Fixture
## A repeating plan of three node points.
func ring_plan() -> RoutePlan:
	var plan := RoutePlan.new()
	plan.repeat_route = true
	for index: int in 3:
		var point := RoutePoint.new()
		point.kind = RoutePoint.Kind.NODE
		point.road_num = 100
		point.node_index = index
		plan.points.append(point)
	return plan

## A fake executor on `line` (null: own route) with `size` vehicles, working at points 0 and 2.
func executor(line: TransitLine, size: int) -> FakeExecutor:
	var fake := FakeExecutor.new()
	fake.plan = ring_plan()
	fake.line = line
	fake.line_size = size
	fake.serviced.assign([0, 2])
	return fake
#endregion

## The gap: START_GAP until a lap is measured, then the lap shared among the vehicles; 0 alone.
func test_gap() -> bool:
	var line := TransitLine.new()
	check(LineSpacing.gap(line, 1) == 0.0 and LineSpacing.gap(null, 3) == 0.0, "One vehicle (or no line) waits for nobody")
	check(LineSpacing.gap(line, 3) == LineSpacing.START_GAP, "Before a lap is measured the start gap applies")
	line.lap_seconds = 900.0
	check(is_equal_approx(LineSpacing.gap(line, 3), 300.0) and is_equal_approx(LineSpacing.gap(line, 4), 225.0), "A 15-minute lap: every 5 minutes with 3, every 3:45 with 4")
	LineSpacing.test_now = 50.0
	check(LineSpacing.wait(line, 0, 3) == 0.0, "Nobody left the point yet: no wait")
	line.departures[0] = 40.0
	check(is_equal_approx(LineSpacing.wait(line, 0, 3), 290.0), "Ten seconds after the one ahead left, 290 s to go")
	check(LineSpacing.wait(line, 0, 1) == 0.0, "Alone on the line: no wait")
	return true

## Departures are logged per point; a vehicle leaving a point again measures a lap, holds left out.
func test_record_departure() -> bool:
	var line := TransitLine.new()
	LineSpacing.test_now = 10.0
	LineSpacing.record_departure(line, 0, 7, 0.0)
	check(is_equal_approx(float(line.departures[0]), 10.0) and line.lap_seconds == 0.0, "The first departure is logged; no lap yet")
	LineSpacing.test_now = 130.0
	LineSpacing.record_departure(line, 0, 7, 20.0)
	check(is_equal_approx(line.lap_seconds, 100.0), "120 s round trip with 20 s of holds: a 100 s lap (%.1f)" % line.lap_seconds)
	LineSpacing.test_now = 260.0
	LineSpacing.record_departure(line, 0, 7, 20.0)
	check(is_equal_approx(line.lap_seconds, lerpf(100.0, 130.0, LineSpacing.LAP_SMOOTHING)), "A slower lap moves the lap time only part of the way")
	LineSpacing.record_departure(line, 2, 7, 20.0)
	check(is_equal_approx(float(line.departures[2]), 260.0), "Each point has its own departure log")
	return true

## Two vehicles put on a line together: the second holds at the terminus until the start gap has
## passed (step 4a), holds don't count into the lap, the measured lap then sets the gap, and a vehicle
## that has caught up holds at a later stop as well (4b).
func test_staggered_start() -> bool:
	var line := TransitLine.new()
	var first_body := Node.new()
	var second_body := Node.new()
	var first: FakeExecutor = executor(line, 2)
	var second: FakeExecutor = executor(line, 2)
	LineSpacing.test_now = 100.0
	check(first.start(first_body) and second.start(second_body), "Both start at the terminus")
	first.tick(first_body)
	check(first.current_point == 2, "The first leaves the terminus at once and stands at point 3")
	second.tick(second_body)
	check(second.current_point == 0 and second.status.begins_with("Holding for line spacing"), "The second holds at the terminus: %s" % second.status)
	LineSpacing.test_now = 110.0
	second.tick(second_body)
	check(second.current_point == 0 and second.status.ends_with("10 s"), "Ten seconds later it still holds: %s" % second.status)
	LineSpacing.test_now = 100.0 + LineSpacing.START_GAP + 0.5
	second.tick(second_body)
	check(second.current_point == 2, "Once the start gap has passed it leaves")
	# Nobody left point 3 yet, so the first leaves it at once.
	LineSpacing.test_now = 160.0
	first.tick(first_body)
	check(first.current_point == 0, "The first serves point 3, leaves at once and is back at the terminus")
	first.tick(first_body)
	check(first.current_point == 2 and is_equal_approx(line.lap_seconds, 60.0), "Its lap of 60 s is measured (%.1f)" % line.lap_seconds)
	# The second has caught up: the first left point 3 just now. It holds there too (step 4b).
	second.tick(second_body)
	check(second.current_point == 2 and second.status.ends_with("30 s"), "The second holds at point 3 for half the lap: %s" % second.status)
	LineSpacing.test_now = 190.0
	second.tick(second_body)
	check(second.current_point == 0, "It leaves point 3 when that has passed")
	second.tick(second_body)
	check(second.current_point == 2, "And the terminus right after: the first left it 30 s ago")
	var expected: float = lerpf(60.0, (190.0 - 120.5) - 30.0, LineSpacing.LAP_SMOOTHING)
	check(is_equal_approx(line.lap_seconds, expected), "Its 30 s hold is left out of its lap: %.2f (expected %.2f)" % [line.lap_seconds, expected])
	first_body.free()
	second_body.free()
	return true

## Points passed without stopping (point 2 here) never hold, even right behind the vehicle ahead.
func test_holds_only_where_working() -> bool:
	var line := TransitLine.new()
	var body := Node.new()
	var fake: FakeExecutor = executor(line, 3)
	LineSpacing.test_now = 300.0
	line.departures[1] = 299.0
	line.departures[2] = 299.0
	fake.start(body)
	fake.tick(body)
	check(fake.current_point == 2, "It drives through point 2 without holding")
	fake.tick(body)
	check(fake.current_point == 2 and fake.status.begins_with("Holding"), "At point 3, where it works, it holds: %s" % fake.status)
	body.free()
	return true

## A vehicle on its own route never holds.
func test_own_route() -> bool:
	var body := Node.new()
	var own: FakeExecutor = executor(null, 3)
	LineSpacing.test_now = 500.0
	own.start(body)
	own.tick(body)
	check(own.current_point == 2 and not own.status.begins_with("Holding"), "An own route leaves at once")
	body.free()
	return true
