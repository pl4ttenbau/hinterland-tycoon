extends RefCounted
## RailTrackRepair on hand-made track records: one fixture per rule, far apart so they never interact.

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(_tree: SceneTree) -> int:
	for test: Callable in [test_kinked_join, test_switch, test_own_handle_wins, test_saved_automatic_handle, test_sharp_kink_left,
			test_tight_bend_left, test_repeat_changes_nothing, test_duplicates, test_input_untouched]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Rail track repair tests: %d failures" % failures)
	return 1 if failures > 0 else 0

static func track(num: int, points: Array) -> Dictionary:
	var out: Array = []
	for point: Variant in points:
		out.append({"pos": point} if point is Array else point)
	return {"num": num, "name": "Fixture %d" % num, "type": "750_MM", "points": out}

static func pos(record: Dictionary, index: int) -> Vector3:
	var p: Array = record.points[index].pos
	return Vector3(p[0], p[1], p[2])

static func find(records: Array, num: int) -> Dictionary:
	for record: Dictionary in records:
		if int(record.num) == num:
			return record
	return {}

static func handle(record: Dictionary, index: int, key: String) -> Vector3:
	var h: Array = record.points[index].get(key, [0, 0, 0])
	return Vector3(h[0], h[1], h[2])

func test_kinked_join() -> bool:
	## Track 1 runs along +x into (20,0,0); track 2 leaves at 45°.
	var records: Array = [
		track(1, [[0, 0, 0], [10, 0, 0], [20, 0, 0]]),
		track(2, [[20, 0, 0], [27.07, 0, 7.07], [40, 0, 20]]),
	]
	var result: Dictionary = RailTrackRepair.repair(records)
	var a: Dictionary = find(result.records, 1)
	var b: Dictionary = find(result.records, 2)
	var into_a: Vector3 = handle(a, 2, "handleIn")
	var into_b: Vector3 = handle(b, 0, "handleOut")
	check(result.aligned == 2 and result.skipped == 0, "Both ends of a 45° continuation get a handle")
	check(not into_a.is_zero_approx() and rad_to_deg((-into_a).angle_to(into_b)) < 0.1, "The line runs straight through the join afterwards")
	## Meeting in the middle: each side turns by half of 45°.
	check(absf(rad_to_deg(Vector3.RIGHT.angle_to(into_b)) - 22.5) < 0.1, "Both sides share the correction")
	for num: int in [1, 2]:
		for index: int in range(3):
			check(pos(find(result.records, num), index) == pos(find(records, num), index), "No point moves")
	return true

func test_switch() -> bool:
	## Track 3 continues into track 4 with a slight kink, track 5 branches off. All three share one line
	## afterwards, set by the two that run straight on, and both branches leave along it.
	var records: Array = [
		track(3, [[80, 0, 0], [90, 0, 0], [100, 0, 0]]),
		track(4, [[100, 0, 0], [110, 0, -1], [120, 0, -2]]),
		track(5, [[100, 0, 0], [110, 0, 4], [120, 0, 10]]),
	]
	var result: Dictionary = RailTrackRepair.repair(records)
	var arriving: Vector3 = -handle(find(result.records, 3), 2, "handleIn")
	var straight_on: Vector3 = handle(find(result.records, 4), 0, "handleOut")
	var branch: Vector3 = handle(find(result.records, 5), 0, "handleOut")
	check(result.aligned == 3 and result.skipped == 0, "All three ends of a switch get a handle")
	check(rad_to_deg(arriving.angle_to(straight_on)) < 0.1 and rad_to_deg(arriving.angle_to(branch)) < 0.1,
		"Straight on and branch both leave along the arriving track")
	check(absf(rad_to_deg(arriving.angle_to(Vector3(10, 0, -1))) - rad_to_deg(arriving.angle_to(Vector3.RIGHT))) < 0.1,
		"The line lies midway between the two straight tracks, the branch does not pull it aside")
	## Handles change directions, and the switch connections are worked out from directions.
	check(RailForkGenerator.generate(records) == RailForkGenerator.generate(result.records), "The switch connects the same tracks as before")
	return true

func test_own_handle_wins() -> bool:
	## Track 6 has a handle set by hand at the join, so track 7 takes the whole correction.
	var records: Array = [
		track(6, [[200, 0, 0], [210, 0, 0], {"pos": [220, 0, 0], "handleIn": [-4, 0, 0]}]),
		track(7, [[220, 0, 0], [230, 0, 4], [240, 0, 14]]),
	]
	var result: Dictionary = RailTrackRepair.repair(records)
	check(result.aligned == 1, "Only the end without a handle is turned")
	check(find(result.records, 6) == find(records, 6), "A handle set by hand is never changed")
	check(rad_to_deg(Vector3.RIGHT.angle_to(handle(find(result.records, 7), 0, "handleOut"))) < 0.1,
		"The free end turns fully onto the handle set by hand")
	return true

func test_saved_automatic_handle() -> bool:
	## Same join as in test_kinked_join, but saved in the editor once: the file now holds the automatic
	## end handles, a third of the way to the next point. They must not count as set by hand.
	var records: Array = [
		track(21, [[1000, 0, 0], [1010, 0, 0], {"pos": [1020, 0, 0], "handleIn": [-3.333, 0, 0], "handleOut": [0, 0, 0]}]),
		track(22, [{"pos": [1020, 0, 0], "handleIn": [0, 0, 0], "handleOut": [2.357, 0, 2.357]}, [1027.07, 0, 7.07], [1040, 0, 20]]),
	]
	var result: Dictionary = RailTrackRepair.repair(records)
	var into_a: Vector3 = handle(find(result.records, 21), 2, "handleIn")
	var into_b: Vector3 = handle(find(result.records, 22), 0, "handleOut")
	check(result.aligned == 2 and rad_to_deg((-into_a).angle_to(into_b)) < 0.1, "Automatic handles from an earlier save are straightened too")
	return true

func test_sharp_kink_left() -> bool:
	## A right angle is no drawing slip: reported, not touched.
	var records: Array = [
		track(8, [[300, 0, 0], [310, 0, 0], [320, 0, 0]]),
		track(9, [[320, 0, 0], [320, 0, 10], [320, 0, 20]]),
	]
	var result: Dictionary = RailTrackRepair.repair(records)
	check(result.aligned == 0 and result.skipped == 2 and result.records == records, "Both ends of a 90° corner are left for manual review")
	var reported: bool = false
	for line: String in result.report:
		reported = reported or (line.contains("track 8") and line.contains("manual review"))
	check(reported, "The skipped corner is named in the report")
	return true

func test_tight_bend_left() -> bool:
	## The branch's next point is only 2 m away and 50° off the line: following the line first would
	## bend the rails like a hairpin. Reported, and the branch stays as drawn.
	var records: Array = [
		track(15, [[800, 0, 0], [810, 0, 0], [820, 0, 0]]),
		track(16, [[820, 0, 0], [830, 0, 0], [840, 0, 0]]),
		track(17, [[820, 0, 0], [821.29, 0, 1.53], [828, 0, 9.5]]),
	]
	var result: Dictionary = RailTrackRepair.repair(records)
	check(result.skipped == 1 and result.aligned == 0 and result.records == records, "A bend that would get too tight is left as drawn")
	check("\n".join(result.report).contains("track 17 start"), "The tight spot is named in the report")
	return true

func test_repeat_changes_nothing() -> bool:
	var records: Array = [
		track(18, [[900, 0, 0], [910, 0, 0], [920, 0, 0]]),
		track(19, [[920, 0, 0], [930, 0.3, -1], [940, 0.6, -2]]),
		track(20, [[920, 0, 0], [930, 0, 4], [940, 0, 10]]),
	]
	var once: Dictionary = RailTrackRepair.repair(records)
	var twice: Dictionary = RailTrackRepair.repair(once.records)
	check(once.aligned == 3 and twice.aligned == 0 and twice.records == once.records, "Repairing a second time changes nothing")
	return true

func test_duplicates() -> bool:
	var records: Array = [
		## Plain duplicate (1 cm apart): merged.
		track(10, [[400, 0, 0], [410, 0, 0], [410, 0, 0.01], [420, 0, 0]]),
		## The second copy carries metadata: that copy survives.
		track(11, [[500, 0, 0], [510, 0, 0], {"pos": [510, 0, 0], "bridge": true}, [520, 0, 0]]),
		## Both copies carry metadata: left alone and reported.
		track(12, [[600, 0, 0], {"pos": [610, 0, 0], "bridge": true}, {"pos": [610, 0, 0], "end": true}, [620, 0, 0]]),
	]
	var result: Dictionary = RailTrackRepair.repair(records)
	check(result.duplicates == 2, "Two duplicates are merged")
	check(find(result.records, 10).points.size() == 3, "A plain duplicate point is removed")
	var kept: Dictionary = find(result.records, 11).points[1]
	check(find(result.records, 11).points.size() == 3 and kept.get("bridge") == true, "The copy with metadata is the one kept")
	check(find(result.records, 12).points.size() == 4, "Duplicates that both carry metadata are left alone")
	return true

func test_input_untouched() -> bool:
	var records: Array = [
		track(13, [[700, 0, 0], [710, 0, 0], [720, 0, 0]]),
		track(14, [[720, 0, 0], [727, 0, 7], [740, 0, 20]]),
	]
	var before: Array = records.duplicate(true)
	RailTrackRepair.repair(records)
	check(records == before, "The caller's records are never modified")
	return true
