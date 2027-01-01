@tool
## Repairs a map's road JSON (roads.json) so that vehicles can really drive wherever roads meet.
##
## Pure data in, data out, like RailTrackRepair: repair() takes the parsed road records and returns repaired
## copies plus a report. It never touches files; road_repair_tool.gd does that, and only with --write.
##
## Background: roads are only connected at their ends. Two ends are connected when they are at the same place
## AND name each other in their "cross" links. Drawing and saving in the editor does both, but only for ends
## that meet exactly. Everything else looks connected on screen while no vehicle can pass.
##
## What it repairs, in this order, since each step relies on the one before:
## 1. Duplicate points: two consecutive points of a road at the same place become one. Otherwise step 3 could
##    cut off a road without any length.
## 2. Ends that just miss each other: an end up to JOIN_TOLERANCE away is moved onto the others.
## 3. Roads joined in their middle are cut in two there. The shape stays exactly the same.
## 4. Links: every end names all the other ends at its place, by the same rules as saving in the editor.
##
## What it never does: move a middle point, or cut a road that a tram track or depot names by its number
## (`pinned`). Those are reported instead.
class_name RoadRepair extends RefCounted

## Consecutive points of a road closer than this (metres) are duplicates. Same as for rails.
const DUPLICATE_TOLERANCE: float = 0.05
## Ends closer to another road's point than this (metres, in height too) were meant to join it. Small enough
## that a bridge never joins the road below.
const JOIN_TOLERANCE: float = 0.3
## Ends that miss by more than that, but less than this, are only reported: it may be on purpose.
const NEAR_MISS: float = 1.0
## Point keys that only describe the shape and the links. A point with any other key carries meaning
## (bridge, exit, ...), and it isn't clear which half should keep that.
const PLAIN_KEYS: Array[String] = ["pos", "handleIn", "handleOut", "cross"]


## Repairs the given road records. The input stays untouched. `pinned` names roads that must not be cut:
## {road number: what is on it, in words}.
## Returns {"records": Array, "report": Array[String], "changed": bool,
## "parts": Dictionary ({number of a cut road: Array[int] of all its parts, in order})}.
static func repair(records: Array, pinned: Dictionary = {}) -> Dictionary:
	var output: Array = records.duplicate(true)
	var report: Array[String] = []
	var merged: int = _merge_duplicates(output, report)
	var moved: int = _join_ends(output, report)
	var parts: Dictionary = {}
	output = _cut_middles(output, pinned, parts, report)
	_link_ends(output, parts)
	var connected: int = _report_connections(records, output, parts, report)
	_report_near_misses(output, report)
	report.append("Summary: %d duplicate point(s) merged, %d end(s) moved, %d road(s) cut, %d new connection(s)." \
		% [merged, moved, parts.size(), connected])
	# Compared as the text that would be written: numbers may be stored as 3 or 3.0 without any difference.
	return {"records": output, "report": report, "parts": parts, "changed": _as_text(records) != _as_text(output)}


## Stops name a road and one of its points. After repair() both may have changed, so every stop on a changed road
## is set to where it stood, on the part that runs there now. `old_records` are the records before repair().
## Changes `interchanges` (the interchanges.json records) in place; returns one line per moved stop.
static func move_stops(interchanges: Array, old_records: Array, result: Dictionary) -> Array[String]:
	var report: Array[String] = []
	var before: Dictionary = _by_num(old_records)
	var after: Dictionary = _by_num(result.records)
	for interchange: Dictionary in interchanges:
		for stop: Dictionary in interchange.get("stops", []):
			var num: int = int(stop.get("roadNum", -1))
			if stop.get("domain") != EnumInfrDomain.ROAD or not before.has(num):
				continue
			if not result.parts.has(num) and before[num].points.size() == after[num].points.size():
				continue
			var old_line: AbstractInfrLine = EditorStopAnchors.line_from_record(EnumInfrDomain.ROAD, before[num])
			var place: LineAnchor = LineAnchor.from_dict(stop)
			if place == null or not place.is_valid_on(old_line):
				report.append("WARNING: stop %d has no valid place on road %d; left for manual review." % [int(stop.num), num])
				continue
			var position: Vector3 = place.position_on(old_line)
			var best: float = INF
			var best_num: int = num
			var best_place: LineAnchor = place
			for part: int in result.parts.get(num, [num]):
				var line: AbstractInfrLine = EditorStopAnchors.line_from_record(EnumInfrDomain.ROAD, after[part])
				var offset: float = line.ensure_curve().get_closest_offset(position)
				var distance: float = line.position_at(offset).distance_to(position)
				# Clearly nearer only: at the cut itself both parts are equally near, and the first one wins.
				if distance < best - 0.01:
					best = distance
					best_num = part
					best_place = LineAnchor.at_curve_offset(line, offset)
			if best_num == num and best_place.same_place(place):
				continue
			stop["roadNum"] = best_num
			best_place.write_to(stop)
			report.append("Stop %d: road %d, %s -> road %d, %s." % [int(stop.num), num, place, best_num, best_place])
	return report


#region Step 1: duplicate points
static func _merge_duplicates(records: Array, report: Array[String]) -> int:
	var merged: int = 0
	for record: Dictionary in records:
		var points: Array = record.points
		var index: int = 0
		while index < points.size() - 1 and points.size() > 2:
			var here: Dictionary = points[index]
			var next: Dictionary = points[index + 1]
			if _pos(here).distance_to(_pos(next)) > DUPLICATE_TOLERANCE:
				index += 1
				continue
			if _has_meaning(here) and _has_meaning(next):
				report.append("WARNING: road %d: points %d and %d coincide but both carry data; left for manual review." \
					% [int(record.num), index + 1, index + 2])
				index += 1
				continue
			# An end stays where it is, since other roads meet it there. Otherwise the point with data stays.
			var keep_next: bool = index + 1 == points.size() - 1 or (_has_meaning(next) and index > 0)
			var keep: Dictionary = next if keep_next else here
			var drop: Dictionary = here if keep_next else next
			for key: String in drop:
				if not keep.has(key):
					keep[key] = drop[key]
			# The handles described a curve through the duplicate; the game works them out anew.
			keep.erase("handleIn")
			keep.erase("handleOut")
			points.remove_at(index if keep_next else index + 1)
			report.append("Road %d: merged duplicate points %d and %d." % [int(record.num), index + 1, index + 2])
			merged += 1
	return merged


static func _has_meaning(point: Dictionary) -> bool:
	return point.keys().any(func(key: String) -> bool: return key not in ["pos", "handleIn", "handleOut"])
#endregion


#region Step 2: ends that just miss each other
static func _join_ends(records: Array, report: Array[String]) -> int:
	var grid: Dictionary = _grid(records)
	var moved: int = 0
	for end: Dictionary in _ends(records):
		var target: Dictionary = _join_target(end, _near(grid, end, JOIN_TOLERANCE))
		if target.is_empty():
			continue
		var gap: float = _pos(target.point).distance_to(_pos(end.point))
		if gap <= RoadEndpointConnection.JOIN_DISTANCE:
			continue
		end.point["pos"] = target.point.pos.duplicate()
		report.append("Road %d: %s moved %.0f cm onto road %d at %s." % [end.num, _end_name(end), gap * 100.0, target.num, _place(end.point)])
		moved += 1
	return moved


## Where `end` belongs: on the nearest middle point, since those never move. Otherwise where most ends are
## already, so that as few as possible move; the lowest road number decides a tie.
static func _join_target(end: Dictionary, others: Array[Dictionary]) -> Dictionary:
	var best: Dictionary = {}
	var nearest: float = INF
	for other: Dictionary in others:
		var gap: float = _pos(other.point).distance_to(_pos(end.point))
		if not other.is_end and gap < nearest:
			nearest = gap
			best = other
	if not best.is_empty():
		return best
	var most: int = 0
	var candidates: Array[Dictionary] = others.duplicate()
	candidates.append(end)
	for candidate: Dictionary in candidates:
		var votes: int = 0
		for other: Dictionary in candidates:
			if _pos(other.point).distance_to(_pos(candidate.point)) <= RoadEndpointConnection.JOIN_DISTANCE:
				votes += 1
		if votes > most or (votes == most and candidate.num < best.num):
			most = votes
			best = candidate
	return best
#endregion


#region Step 3: roads joined in their middle
static func _cut_middles(records: Array, pinned: Dictionary, parts: Dictionary, report: Array[String]) -> Array:
	var grid: Dictionary = _grid(records)
	# {road number: {point index: number of the road that joins there}}
	var cuts: Dictionary = {}
	for end: Dictionary in _ends(records):
		for other: Dictionary in _near(grid, end, RoadEndpointConnection.JOIN_DISTANCE):
			if not other.is_end:
				cuts.get_or_add(other.num, {})[other.index] = end.num
	var next_num: int = 1
	for record: Dictionary in records:
		next_num = maxi(next_num, int(record.num) + 1)
	var output: Array = []
	var added: Array = []
	for record: Dictionary in records:
		output.append(record)
		var num: int = int(record.num)
		if not cuts.has(num):
			continue
		if pinned.has(num):
			report.append("WARNING: road %d should be cut, but there is %s on it; left for manual review." % [num, pinned[num]])
			continue
		var places: Array[int] = []
		for index: int in cuts[num]:
			if record.points[index].keys().any(func(key: String) -> bool: return key not in PLAIN_KEYS):
				report.append("WARNING: road %d should be cut at point %d, but that point carries data; left for manual review." % [num, index + 1])
			else:
				places.append(index)
		if places.is_empty():
			continue
		places.sort()
		var pieces: Array[Array] = _cut_points(record, places)
		var nums: Array[int] = [num]
		record["points"] = pieces[0]
		for piece: int in range(1, pieces.size()):
			var rest: Dictionary = record.duplicate(true)
			rest["num"] = next_num
			rest["points"] = pieces[piece]
			added.append(rest)
			nums.append(next_num)
			report.append("Road %d: cut at %s, where road %d joins. The part behind it is road %d now." \
				% [num, _place(pieces[piece][0]), cuts[num][places[piece - 1]], next_num])
			next_num += 1
		parts[num] = nums
	output.append_array(added)
	return output


## The points of `record`, cut at the given indexes; each of those points ends one piece and starts the next.
## It gets the curve's handles there. Only it needs them: the smoothing of every other point looks no
## further than its two neighbours, and those stay the same.
static func _cut_points(record: Dictionary, places: Array[int]) -> Array[Array]:
	var curve: Curve3D = EditorStopAnchors.line_from_record(EnumInfrDomain.ROAD, record).ensure_curve()
	var pieces: Array[Array] = []
	var from: int = 0
	var bounds: Array[int] = places.duplicate()
	bounds.append(record.points.size() - 1)
	for to: int in bounds:
		var points: Array = record.points.slice(from, to + 1).duplicate(true)
		if from > 0:
			points[0]["handleIn"] = [0.0, 0.0, 0.0]
			points[0]["handleOut"] = InfrJsonStore.vec_array(curve.get_point_out(from))
		if to < record.points.size() - 1:
			points[-1]["handleIn"] = InfrJsonStore.vec_array(curve.get_point_in(to))
			points[-1]["handleOut"] = [0.0, 0.0, 0.0]
		pieces.append(points)
		from = to
	return pieces
#endregion


#region Step 4: links
## The automatic links are made anew for the whole map, exactly as saving in the editor does. Links set by hand
## stay; where they name a road that was cut, they get the part that is at their place.
static func _link_ends(records: Array, parts: Dictionary) -> void:
	var roads: Dictionary = _by_num(records)
	for record: Dictionary in records:
		for point: Dictionary in record.points:
			var by_hand: Array = point.get("cross", {}).get("connectiveRoads", [])
			for index: int in by_hand.size():
				for part: int in parts.get(int(by_hand[index]), []):
					if roads[part].points.any(func(other: Dictionary) -> bool: return _pos(other).distance_to(_pos(point)) <= JOIN_TOLERANCE):
						by_hand[index] = part
						break
	RoadEndpointConnection.update_json(roads)


## Says which roads are connected now that weren't before, and warns if it should ever be the other way round.
## Returns how many new connections there are.
static func _report_connections(before: Array, after: Array, parts: Dictionary, report: Array[String]) -> int:
	var old_num: Dictionary = {}
	for num: int in parts:
		for part: int in parts[num]:
			old_num[part] = num
	var earlier: Dictionary = _connections(before, {})
	var now: Dictionary = _connections(after, old_num)
	var added: int = 0
	for pair: Vector2i in now:
		for place: Vector3 in now[pair]:
			if not _has_place(earlier, pair, place):
				added += 1
				report.append("Roads %d and %d are connected now at %.0f, %.0f." % [pair.x, pair.y, place.x, place.z])
	for pair: Vector2i in earlier:
		for place: Vector3 in earlier[pair]:
			if not _has_place(now, pair, place):
				report.append("WARNING: roads %d and %d are no longer connected at %.0f, %.0f." % [pair.x, pair.y, place.x, place.z])
	return added


static func _has_place(connections: Dictionary, pair: Vector2i, place: Vector3) -> bool:
	return connections.get(pair, []).any(func(other: Vector3) -> bool: return other.distance_to(place) <= NEAR_MISS)


## Where a vehicle can change roads: {Vector2i(lower number, higher number): Array of places}. Same rule as
## RoadPathfinder: the points are close enough, and one of them names the other road. Parts of a cut road
## count as the old road (`old_num`), and the cut itself is no connection.
static func _connections(records: Array, old_num: Dictionary) -> Dictionary:
	var grid: Dictionary = _grid(records)
	var found: Dictionary = {}
	for cell: Vector3i in grid:
		for entry: Dictionary in grid[cell]:
			var linked: Array[int] = _links(entry.point)
			if linked.is_empty():
				continue
			for other: Dictionary in _near(grid, entry, RoadPathfinder.JOIN_TOLERANCE):
				var a: int = old_num.get(entry.num, entry.num)
				var b: int = old_num.get(other.num, other.num)
				var pair := Vector2i(mini(a, b), maxi(a, b))
				if a != b and other.num in linked and not _has_place(found, pair, _pos(entry.point)):
					found.get_or_add(pair, []).append(_pos(entry.point))
	return found


static func _links(point: Dictionary) -> Array[int]:
	var nums: Array[int] = []
	for key: String in ["connectiveRoads", "autoConnectiveRoads"]:
		for num: Variant in point.get("cross", {}).get(key, []):
			nums.append(int(num))
	return nums


## Ends that are close to another road but too far off to be moved without asking.
static func _report_near_misses(records: Array, report: Array[String]) -> void:
	var grid: Dictionary = _grid(records)
	for end: Dictionary in _ends(records):
		var linked: Array[int] = _links(end.point)
		for other: Dictionary in _near(grid, end, NEAR_MISS):
			var gap: float = _pos(other.point).distance_to(_pos(end.point))
			# Two ends find each other twice; the lower number tells. Linked roads meet properly already.
			if gap <= JOIN_TOLERANCE or other.num in linked or end.num in _links(other.point) or (other.is_end and other.num < end.num):
				continue
			report.append("WARNING: road %d: %s misses road %d by %.0f cm at %s. Move it there in the editor if they should meet." \
				% [end.num, _end_name(end), other.num, gap * 100.0, _place(end.point)])
#endregion


#region Helpers
static func _by_num(records: Array) -> Dictionary:
	var result: Dictionary = {}
	for record: Dictionary in records:
		result[int(record.num)] = record
	return result


static func _as_text(records: Array) -> String:
	var copy: Array = records.duplicate(true)
	InfrJsonStore.round_positions(copy)
	return InfrJsonStore.format_json(copy)


## One point of a road with what is needed to talk about it. `point` is the record's own dictionary.
static func _entry(record: Dictionary, index: int) -> Dictionary:
	return {"num": int(record.num), "index": index, "point": record.points[index],
		"is_end": index == 0 or index == record.points.size() - 1}


static func _ends(records: Array) -> Array[Dictionary]:
	var ends: Array[Dictionary] = []
	for record: Dictionary in records:
		ends.append(_entry(record, 0))
		ends.append(_entry(record, record.points.size() - 1))
	return ends


## All points in cells of one metre, so that looking for neighbours doesn't go through the whole map.
static func _grid(records: Array) -> Dictionary:
	var grid: Dictionary = {}
	for record: Dictionary in records:
		for index: int in record.points.size():
			grid.get_or_add(Vector3i(_pos(record.points[index]).floor()), []).append(_entry(record, index))
	return grid


## The points of OTHER roads within `radius` (at most one metre) of `entry`. Points that _join_ends() has moved
## may be in the cell next to their own by now; the search covers the neighbouring cells anyway.
static func _near(grid: Dictionary, entry: Dictionary, radius: float) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var place: Vector3 = _pos(entry.point)
	var cell := Vector3i(place.floor())
	for x: int in range(-1, 2):
		for y: int in range(-1, 2):
			for z: int in range(-1, 2):
				for other: Dictionary in grid.get(cell + Vector3i(x, y, z), []):
					if other.num != entry.num and _pos(other.point).distance_to(place) <= radius:
						found.append(other)
	return found


static func _pos(point: Dictionary) -> Vector3:
	return WorldUtils.vec3_from_float_arr(point.pos)


static func _place(point: Dictionary) -> String:
	return "%.0f, %.0f" % [point.pos[0], point.pos[2]]


static func _end_name(end: Dictionary) -> String:
	return "its start" if end.index == 0 else "its end"
#endregion
