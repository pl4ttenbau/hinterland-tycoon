extends RefCounted
## RoadRepair on hand-made road records, one fixture per rule, and then on the real maps, in memory only.

const MAPS: Array[String] = ["franzburger", "harzmountains", "mpsb", "sachalin"]

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(_tree: SceneTree) -> int:
	GameTypes.ensure_initialized()
	for test: Callable in [test_end_just_misses, test_cut_keeps_shape, test_two_cuts_and_stops, test_by_hand_links,
			test_left_alone, test_duplicates, test_near_miss_and_bridge, test_real_maps]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Road repair tests: %d failures" % failures)
	return 1 if failures > 0 else 0

static func road(num: int, points: Array) -> Dictionary:
	var out: Array = []
	for point: Variant in points:
		out.append({"pos": point} if point is Array else point)
	return {"num": num, "name": "Fixture %d" % num, "type": "rural_road", "points": out}

static func find(records: Array, num: int) -> Dictionary:
	for record: Dictionary in records:
		if int(record.num) == num:
			return record
	return {}

## The roads named at a point, sorted.
static func links(record: Dictionary, index: int) -> Array[int]:
	var nums: Array[int] = RoadRepair._links(record.points[index])
	nums.sort()
	return nums

static func says(result: Dictionary, text: String) -> bool:
	return result.report.any(func(line: String) -> bool: return line.contains(text))

## Darlingerode on the Harz map: two linked roads, and a third that starts 10 cm above them.
func test_end_just_misses() -> bool:
	var records: Array = [
		road(14, [[2133.3, 24.7, 1692.0], [2111.3, 25.99, 1694.2]]),
		road(15, [{"pos": [2133.3, 24.6, 1692.0], "cross": {"autoConnectiveRoads": [283]}}, [2167.9, 41.3, 1805.2]]),
		road(283, [[2188.18, 19.64, 1619.52], {"pos": [2133.3, 24.6, 1692.0], "cross": {"autoConnectiveRoads": [15]}}]),
	]
	var untouched: Array = records.duplicate(true)
	var result: Dictionary = RoadRepair.repair(records)
	check(find(result.records, 14).points[0].pos == [2133.3, 24.6, 1692.0], "The one that is off moves onto the other two")
	check(links(find(result.records, 14), 0) == [15, 283] and links(find(result.records, 15), 0) == [14, 283]
		and links(find(result.records, 283), 1) == [14, 15], "Each end names both others")
	check(says(result, "Roads 14 and 15 are connected now") and says(result, "Roads 14 and 283 are connected now")
		and says(result, "2 new connection(s)"), "The report names what is new, and only that: %s" % [result.report])
	check(records == untouched, "The input stays as it was")
	check(result.changed and not RoadRepair.repair(result.records).changed, "A second run has nothing to do")
	return true

func test_cut_keeps_shape() -> bool:
	var records: Array = [
		road(1, [[0, 0, 0], [40, 2, 15], [90, 5, 10], [130, 4, 60], [200, 0, 70]]),
		road(2, [[90, 5, 10], [95, 5, -60]]),
		road(3, [[200, 0, 70], [260, 0, 70]]),
	]
	records[0].points[4]["cross"] = {"autoConnectiveRoads": [3]}
	records[2].points[0]["cross"] = {"autoConnectiveRoads": [1]}
	var before: Curve3D = EditorStopAnchors.line_from_record(EnumInfrDomain.ROAD, records[0]).ensure_curve()
	var result: Dictionary = RoadRepair.repair(records)
	check(result.parts == {1: [1, 4]} and result.records.size() == 4, "Road 1 is cut in two, the rest gets a new number")
	var first: Dictionary = find(result.records, 1)
	var second: Dictionary = find(result.records, 4)
	check(first.points.size() == 3 and second.points.size() == 3 and second.type == "rural_road", "Both parts have the point of the cut")
	check(links(first, 2) == [2, 4] and links(second, 0) == [1, 2] and links(find(result.records, 2), 0) == [1, 4], "All three ends are linked")
	check(links(find(result.records, 3), 0) == [4] and links(second, 2) == [3], "The neighbour at the far end names the new road")
	check(not says(result, "WARNING"), "No connection is lost: %s" % [result.report])
	var a: Curve3D = EditorStopAnchors.line_from_record(EnumInfrDomain.ROAD, first).ensure_curve()
	var b: Curve3D = EditorStopAnchors.line_from_record(EnumInfrDomain.ROAD, second).ensure_curve()
	var furthest: float = 0.0
	for step: int in 41:
		var place: Vector3 = before.sample_baked(before.get_baked_length() * step / 40.0)
		furthest = maxf(furthest, minf(a.get_closest_point(place).distance_to(place), b.get_closest_point(place).distance_to(place)))
	check(furthest < 0.05, "The road runs where it ran, at most %.3f m off" % furthest)
	return true

func test_two_cuts_and_stops() -> bool:
	var records: Array = [
		road(1, [[0, 0, 0], [50, 0, 0], [100, 0, 0], [150, 0, 0], [200, 0, 0]]),
		road(2, [[50, 0, 0], [50, 0, 50]]),
		road(3, [[150, 0, -50], [150, 0, 0]]),
		road(9, [[0, 0, 500], [50, 0, 500]]),
	]
	var stops: Array = [{"stops": [
		{"num": 1, "domain": "ROAD", "roadNum": 1, "nodeIndex": 0, "nodeOffset": 20.0},
		{"num": 2, "domain": "ROAD", "roadNum": 1, "nodeIndex": 2},
		{"num": 3, "domain": "ROAD", "roadNum": 1, "nodeIndex": 3, "nodeOffset": 15.0},
		{"num": 4, "domain": "ROAD", "roadNum": 9, "nodeIndex": 1},
		{"num": 5, "domain": "RAIL", "trackNum": 1, "nodeIndex": 2},
	]}]
	var result: Dictionary = RoadRepair.repair(records)
	check(result.parts == {1: [1, 10, 11]}, "Two cuts make three roads: %s" % result.parts)
	var moved: Array[String] = RoadRepair.move_stops(stops, records, result)
	var after: Array = stops[0].stops
	check(moved.size() == 2, "Only the stops behind a cut change: %s" % [moved])
	check(after[0].roadNum == 1 and after[0].nodeIndex == 0 and after[0].nodeOffset == 20.0, "A stop before the cuts stays")
	check(after[1].roadNum == 10 and after[1].nodeIndex == 1 and not after[1].has("nodeOffset"), "One on a middle point keeps its point")
	check(after[2].roadNum == 11 and after[2].nodeIndex == 0 and absf(after[2].nodeOffset - 15.0) < 0.05, "One behind the second cut moves to the last part")
	check(after[3] == {"num": 4, "domain": "ROAD", "roadNum": 9, "nodeIndex": 1} and not after[4].has("roadNum"), "Other roads and rails stay")
	return true

func test_by_hand_links() -> bool:
	var records: Array = [
		road(1, [[0, 0, 0], [50, 0, 0], [100, 0, 0]]),
		road(2, [[50, 0, 0], [50, 0, 50]]),
		road(3, [{"pos": [100, 0, 0], "cross": {"connectiveRoads": [1]}}, [150, 0, 0]]),
	]
	var result: Dictionary = RoadRepair.repair(records)
	check(find(result.records, 3).points[0].cross == {"connectiveRoads": [4]}, "A link set by hand follows to the part at its place")
	return true

func test_left_alone() -> bool:
	var records: Array = [
		road(1, [[0, 0, 0], [50, 0, 0], [100, 0, 0]]),
		road(2, [[50, 0, 0], [50, 0, 50]]),
		road(3, [[0, 0, 300], {"pos": [50, 0, 300], "bridge": true}, [100, 0, 300]]),
		road(4, [[50, 0, 300], [50, 0, 350]]),
	]
	var result: Dictionary = RoadRepair.repair(records, {1: "a tram track"})
	check(result.parts.is_empty() and result.records.size() == 4, "Neither road is cut")
	check(says(result, "a tram track on it") and says(result, "carries data"), "and the report says why: %s" % [result.report])
	return true

## Wernigerode's road 41 had its last point twice, and the neighbours met both.
func test_duplicates() -> bool:
	var records: Array = [
		road(1, [[0, 0, 0], [50, 0, 0], [100, 0, 0], {"pos": [100, 0, 0], "cross": {"autoConnectiveRoads": [2]}}]),
		road(2, [{"pos": [100, 0, 0], "cross": {"autoConnectiveRoads": [1]}}, [150, 0, 0]]),
	]
	var result: Dictionary = RoadRepair.repair(records)
	check(find(result.records, 1).points.size() == 3 and result.parts.is_empty(), "The points are merged instead of cutting between them")
	check(links(find(result.records, 1), 2) == [2] and not says(result, "connected"), "and the connection stays as it was")
	return true

func test_near_miss_and_bridge() -> bool:
	var records: Array = [
		road(1, [[0, 0, 0], [50, 0, 0]]),
		road(2, [[50.6, 0, 0], [100, 0, 0]]),
		road(3, [[50, 5, 0], [50, 5, 80]]),
	]
	var result: Dictionary = RoadRepair.repair(records)
	check(not result.changed and says(result, "misses road 2 by 60 cm"), "60 cm are reported, not moved: %s" % [result.report])
	check(not says(result, "road 3"), "A road on a bridge above is no neighbour")
	return true

## Whatever the maps contain: afterwards no road ends on another one's middle unless the report says so, nothing that was
## connected comes apart, and a second run has nothing left to do.
func test_real_maps() -> bool:
	for map: String in MAPS:
		var source: InfrCatalogReadResult = InfrJsonStore.read_records(MapPaths.json(map, "roads"))
		check(source.ok and source.exists, "%s has roads" % map)
		if not source.ok or not source.exists:
			continue
		var result: Dictionary = RoadRepair.repair(source.records)
		print("%s: %s" % [map, result.report[-1]])
		check(InfrJsonStore.validate_records(result.records).is_empty(), "%s: the result is valid" % map)
		check(not says(result, "no longer connected"), "%s: no connection is lost" % map)
		check(not RoadRepair.repair(result.records).changed, "%s: a second run changes nothing" % map)
		if not says(result, "left for manual review"):
			var grid: Dictionary = RoadRepair._grid(result.records)
			for end: Dictionary in RoadRepair._ends(result.records):
				for other: Dictionary in RoadRepair._near(grid, end, RoadPathfinder.JOIN_TOLERANCE):
					check(other.is_end, "%s: road %d ends in the middle of road %d" % [map, end.num, other.num])
					check(other.num in RoadRepair._links(end.point), "%s: road %d names road %d where they meet" % [map, end.num, other.num])
	return true
