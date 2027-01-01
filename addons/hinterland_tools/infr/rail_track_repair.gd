@tool
## Repairs common faults in a map's rail track JSON (tracks.json): duplicate points, and kinks where
## tracks meet, at plain joins as well as at switches.
##
## Pure data in, data out: `repair()` takes the parsed track records and returns repaired copies plus a
## human-readable report. It never touches files or the scene; RailTrackRepairCli does that, and only
## with --write. That keeps every change reviewable as a plan first, and makes the logic easy to test.
##
## Background: tracks are polylines of authored points. The game turns each into a centripetal
## Catmull-Rom curve (InfrUtils.smooth_curve3d), one track at a time. At an open end without a handle,
## the curve simply aims at the neighbouring point. So where tracks meet, each aims somewhere else and
## the line gets a corner, however well each track is curved on its own. Smoothing cannot fix that,
## because it never sees two tracks at once. Trains drive exactly on the drawn rails, so they jolt there.
##
## What it repairs:
## 1. Duplicate points: consecutive points of one track at (almost) the same position. Catmull-Rom has no
##    direction there and falls back to a sharp corner. The two are merged, keeping any metadata.
## 2. Kinks where tracks meet: the track ends get curve handles on one shared line through the meeting
##    point. At a switch the two ends that run straightest into each other set that line, and the
##    branches leave along it before they bend away, like the rails of a real switch.
##
## What it never changes: the position of any point (apart from merging duplicates), and any handle that
## was set by hand. If one of two ends has its own handle, the other one is turned onto it.
class_name RailTrackRepair extends RefCounted

## Consecutive points closer than this (in metres, 3D) count as duplicates.
const DUPLICATE_TOLERANCE: float = 0.05
## Points of different tracks closer than this (in metres, 3D) count as the same physical point. Track
## ends are snapped together when drawn, so real joins are far closer; 0.25 m tolerates rounding.
const JOIN_TOLERANCE: float = 0.25
## Track ends off the shared line by less than this are left alone: invisible, and not worth a handle.
const MIN_KINK_DEGREES: float = 1.0
## Ends turned away from each other by more than this are reported but not touched. A corner that sharp
## is no drawing slip; it needs a look by hand (a missing curve, a misplaced end, or two tracks that only
## happen to touch). The same limit RailForkGenerator uses for what a train can run through.
const MAX_KINK_DEGREES: float = 60.0
## A new handle may not bend the track tighter than this (radius in metres, plan view), unless it was
## that tight before. Happens when the next point is close and far off the line; the point has to be
## moved by hand then, so the spot is only reported.
const MIN_BEND_RADIUS: float = 5.0
## Handle lengths to try, as a share of the distance to the next point. The gentlest bend wins. A third
## is what the automatic smoothing uses.
const HANDLE_SHARES: Array[float] = [0.33, 0.25, 0.4, 0.45, 0.5, 0.55, 0.6]
## An end handle this close (metres) to what the automatic smoothing gives counts as automatic, not as
## set by hand. Covers the rounding in the file.
const AUTO_HANDLE_TOLERANCE: float = 0.02
## How many pieces a stretch is cut into to find its tightest bend.
const BEND_SAMPLES: int = 40
## Point keys that only describe geometry. A point with any other key carries meaning (fork, end,
## bridge, ...) and must not move or be merged away.
const GEOMETRY_KEYS: Array[String] = ["pos", "handleIn", "handleOut"]

## Repair the given track records. The input stays untouched.
## Returns {"records": Array (repaired deep copy), "report": Array[String], "duplicates": int,
## "aligned": int (track ends given a handle), "skipped": int (track ends left for manual review)}.
static func repair(records: Array) -> Dictionary:
	var output: Array = records.duplicate(true)
	var report: Array[String] = []
	var duplicates: int = 0
	for record: Dictionary in output:
		duplicates += _merge_duplicates(record, report)
	var joins: Dictionary = _align_joins(output, report)
	report.append("Summary: %d duplicate point(s) merged, %d track end(s) given a handle, %d left for manual review." \
		% [duplicates, joins.aligned, joins.skipped])
	return {"records": output, "report": report, "duplicates": duplicates,
		"aligned": joins.aligned, "skipped": joins.skipped}

#region Step 1: duplicate points
## Merge runs of consecutive duplicate points within one record. Returns how many points were removed.
## Of each duplicate pair the copy with metadata survives; if both carry metadata they are left as they
## are and reported, since merging would have to pick one meaning over the other.
static func _merge_duplicates(record: Dictionary, report: Array[String]) -> int:
	var points: Array = record.points
	var removed: int = 0
	var index: int = 0
	while index < points.size() - 1:
		var here: Dictionary = points[index]
		var next: Dictionary = points[index + 1]
		if _pos(here).distance_to(_pos(next)) > DUPLICATE_TOLERANCE:
			index += 1
			continue
		var here_meta: bool = _has_metadata(here)
		var next_meta: bool = _has_metadata(next)
		if here_meta and next_meta:
			report.append("Track %d: points %d and %d coincide but both carry metadata; left for manual review." \
				% [int(record.num), index + 1, index + 2])
			index += 1
			continue
		## Keep the meaningful one. Its authored handles described a curve through a duplicate point and
		## are stale now, so the game recomputes them.
		var keep: Dictionary = next if next_meta else here
		keep.erase("handleIn")
		keep.erase("handleOut")
		points[index] = keep
		points.remove_at(index + 1)
		report.append("Track %d: merged duplicate points %d and %d." % [int(record.num), index + 1, index + 2])
		removed += 1
		## Stay on this index: a third copy may follow.
	return removed
#endregion

#region Step 2: kinks where tracks meet
## Visit every spot where two or more track ends meet, once, and line its ends up.
static func _align_joins(records: Array, report: Array[String]) -> Dictionary:
	var locations: Array[Dictionary] = _all_points(records)
	var visited: Dictionary = {}
	var aligned: int = 0
	var skipped: int = 0
	for entry: Dictionary in locations:
		if not entry.is_end or visited.has(_key(entry)):
			continue
		var arms: Array[Dictionary] = []
		for near: Dictionary in _points_near(locations, _pos(entry.point)):
			## Points in the middle of a track only pass by; trains cannot change tracks there.
			if not near.is_end:
				continue
			visited[_key(near)] = true
			var arm: Dictionary = _arm(near)
			if not arm.is_empty():
				arms.append(arm)
		if arms.size() < 2:
			continue
		var result: Dictionary = _align_arms(arms, _pos(entry.point), report)
		aligned += result.aligned
		skipped += result.skipped
	return {"aligned": aligned, "skipped": skipped}

## One track end seen from the meeting point: where it heads, and whether that is fixed.
## "direction" points INTO the track. "fixed" ends have a handle set by hand and are never changed.
## Empty if the track has no direction there (its next point sits on the end).
static func _arm(end: Dictionary) -> Dictionary:
	var chord: Vector3 = _pos(_neighbour(end).point) - _pos(end.point)
	var handle: Vector3 = _authored_handle(end)
	## Saving a track in the editor also writes the handles that were only smoothed automatically. At an
	## end that is a third of the way to the next point (InfrUtils.smooth_curve3d). Nobody chose those, and
	## taking them for hand-made would keep the kink for good once a track has been saved.
	if handle.distance_to(chord / 3.0) <= AUTO_HANDLE_TOLERANCE:
		handle = Vector3.ZERO
	var direction: Vector3 = chord if handle.is_zero_approx() else handle
	if _flat(chord).is_zero_approx() or _flat(direction).is_zero_approx():
		return {}
	return {"end": end, "direction": direction.normalized(), "chord_length": chord.length(),
		"fixed": not handle.is_zero_approx(), "tight": false}

## Give the free ends of one meeting point handles along the shared line.
static func _align_arms(arms: Array[Dictionary], spot: Vector3, report: Array[String]) -> Dictionary:
	var handles: Dictionary = {}
	var targets: Dictionary = {}
	## An end that cannot follow without bending too tightly keeps its direction, and the others have to
	## turn onto it instead. So each such find starts the meeting point over; at most once per end.
	var settled: bool = false
	while not settled:
		settled = true
		handles.clear()
		targets = _target_directions(arms)
		for i: int in targets:
			var arm: Dictionary = arms[i]
			if arm.fixed or _degrees(arm.direction, targets[i]) < MIN_KINK_DEGREES:
				continue
			var handle: Vector3 = _gentlest_handle(arm, targets[i])
			if handle.is_zero_approx():
				arm.fixed = true
				arm.tight = true
				settled = false
				break
			handles[i] = handle
	var turned: Array[String] = []
	var left: Array[String] = []
	for i: int in range(arms.size()):
		var arm: Dictionary = arms[i]
		if handles.has(i):
			turned.append("%s by %.0f°" % [_end_label(arm.end), _degrees(arm.direction, targets[i])])
			_set_handle(arm.end, handles[i])
		elif not targets.has(i):
			left.append("%s turns off by more than %.0f°" % [_end_label(arm.end), MAX_KINK_DEGREES])
		elif _degrees(arm.direction, targets[i]) >= MIN_KINK_DEGREES:
			left.append("%s is %.0f° off the line, %s" % [_end_label(arm.end), _degrees(arm.direction, targets[i]),
				"but following it would bend too tightly" if arm.tight else "but has its own handle"])
	var place: String = "%s at (%.0f, %.0f)" % ["Join" if arms.size() == 2 else "Switch", spot.x, spot.z]
	if not turned.is_empty():
		report.append("%s: turned %s." % [place, ", ".join(turned)])
	if not left.is_empty():
		report.append("%s: %s; left for manual review." % [place, ", ".join(left)])
	return {"aligned": turned.size(), "skipped": left.size()}

## The direction each end should have, by index into `arms`. Ends that fit no line are missing.
##
## The two ends that run straightest into each other make the first line through the point. Every other
## end then joins the line it is closest to, unless two remaining ends fit each other better: that is
## a second line, as in a double switch where two tracks cross.
static func _target_directions(arms: Array[Dictionary]) -> Dictionary:
	var free: Array = range(arms.size())
	var lines: Array[Vector3] = []
	var targets: Dictionary = {}
	while not free.is_empty():
		var best_turn: float = MAX_KINK_DEGREES
		var best_ends: Array = []
		var best_line: Vector3 = Vector3.ZERO
		for i: int in free:
			for line: Vector3 in lines:
				for side: Vector3 in [line, -line]:
					if _degrees(arms[i].direction, side) < best_turn:
						best_turn = _degrees(arms[i].direction, side)
						best_ends = [i]
						best_line = side
		for i: int in free:
			for j: int in free:
				## Running straight through means the two ends point in opposite directions.
				if i < j and _degrees(-arms[i].direction, arms[j].direction) < best_turn:
					best_turn = _degrees(-arms[i].direction, arms[j].direction)
					best_ends = [i, j]
		if best_ends.is_empty():
			break
		if best_ends.size() == 1:
			targets[best_ends[0]] = best_line
		else:
			var through: Vector3 = _through_line(arms[best_ends[0]], arms[best_ends[1]])
			lines.append(through)
			targets[best_ends[0]] = -through
			targets[best_ends[1]] = through
		for index: int in best_ends:
			free.erase(index)
	return targets

## The shared line from end `a` through the point into end `b`. A fixed end sets it alone; otherwise they
## meet in the middle, in plan view and in slope, so each side turns by half the kink.
static func _through_line(a: Dictionary, b: Dictionary) -> Vector3:
	var arriving: Vector3 = -a.direction
	var leaving: Vector3 = b.direction
	if a.fixed != b.fixed:
		return arriving if a.fixed else leaving
	var flat: Vector3 = (_flat(arriving).normalized() + _flat(leaving).normalized()).normalized()
	var slope: float = (arriving.y / _flat(arriving).length() + leaving.y / _flat(leaving).length()) / 2.0
	return (flat + Vector3.UP * slope).normalized()

## The handle along `direction` that bends the track's first stretch least, or ZERO if even that one is
## too tight (see MIN_BEND_RADIUS).
static func _gentlest_handle(arm: Dictionary, direction: Vector3) -> Vector3:
	var end: Dictionary = arm.end
	var curve: Curve3D = _track_curve(end.points)
	## The stretch seen from the meeting point: end point, its handle, the next point's handle, next point.
	var at_start: bool = end.index == 0
	var next: int = _neighbour(end).index
	var near_point: Vector3 = curve.get_point_position(end.index)
	var far_point: Vector3 = curve.get_point_position(next)
	var far_handle: Vector3 = curve.get_point_in(next) if at_start else curve.get_point_out(next)
	var old_handle: Vector3 = curve.get_point_out(end.index) if at_start else curve.get_point_in(end.index)
	var old_radius: float = _tightest_radius(near_point, old_handle, far_handle, far_point)
	var best: Vector3 = Vector3.ZERO
	var best_radius: float = -1.0
	for share: float in HANDLE_SHARES:
		var handle: Vector3 = direction * arm.chord_length * share
		var radius: float = _tightest_radius(near_point, handle, far_handle, far_point)
		if radius > best_radius:
			best = handle
			best_radius = radius
	return best if best_radius >= minf(MIN_BEND_RADIUS, old_radius) else Vector3.ZERO

## The track's curve as the game builds it: authored handles kept, all others smoothed.
static func _track_curve(points: Array) -> Curve3D:
	var curve := Curve3D.new()
	for point: Dictionary in points:
		curve.add_point(_pos(point), _handle(point, "handleIn"), _handle(point, "handleOut"))
	InfrUtils.smooth_curve3d(curve, true)
	return curve

## Smallest radius (metres, plan view) of the cubic Bezier from `a` to `b`. Handles are relative to
## their point. Radius of a curve: speed³ / |speed × acceleration|.
static func _tightest_radius(a: Vector3, a_handle: Vector3, b_handle: Vector3, b: Vector3) -> float:
	## The three control legs; speed and acceleration follow from them.
	var first: Vector3 = _flat(a_handle)
	var last: Vector3 = _flat(-b_handle)
	var middle: Vector3 = _flat(b - a) - first - last
	var tightest: float = INF
	for step: int in range(BEND_SAMPLES + 1):
		var t: float = float(step) / BEND_SAMPLES
		var speed: Vector3 = 3.0 * ((1.0 - t) * (1.0 - t) * first + 2.0 * (1.0 - t) * t * middle + t * t * last)
		var acceleration: Vector3 = 6.0 * ((1.0 - t) * (middle - first) + t * (last - middle))
		var bend: float = speed.cross(acceleration).length()
		if bend > 0.000001:
			tightest = minf(tightest, pow(speed.length(), 3.0) / bend)
	return tightest
#endregion

#region Helpers
## Every point of every record, with where it sits: {num, index, is_end, point (the live Dictionary)}.
static func _all_points(records: Array) -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	for record: Dictionary in records:
		var last: int = record.points.size() - 1
		for index: int in range(record.points.size()):
			all.append({"num": int(record.num), "index": index, "is_end": index == 0 or index == last,
				"point": record.points[index], "points": record.points})
	return all

## Every point within JOIN_TOLERANCE of `position`, from any track.
## A linear scan: maps have a few thousand points and this runs once per track end, well under a second.
static func _points_near(locations: Array[Dictionary], position: Vector3) -> Array[Dictionary]:
	var near: Array[Dictionary] = []
	for entry: Dictionary in locations:
		if _pos(entry.point).distance_to(position) <= JOIN_TOLERANCE:
			near.append(entry)
	return near

## The point next to a track end, on the inside: the one that sets the curve's direction at that end.
static func _neighbour(end: Dictionary) -> Dictionary:
	var points: Array = end.points
	var index: int = 1 if end.index == 0 else points.size() - 2
	return {"num": end.num, "index": index, "is_end": index == 0 or index == points.size() - 1,
		"point": points[index], "points": points}

## Stable identity of a point: its track and index. The point Dictionary itself cannot serve, because
## Godot hashes Dictionary keys by content, and the content changes when the point moves.
static func _key(entry: Dictionary) -> String:
	return "%d:%d" % [entry.num, entry.index]

## The handle set by hand at a track end, on the side that lies in the track; ZERO if there is none.
static func _authored_handle(end: Dictionary) -> Vector3:
	return _handle(end.point, "handleOut" if end.index == 0 else "handleIn")

## A point's stored handle. Older maps saved only handleIn and meant handleOut to mirror it
## (see InfrNodeMapper).
static func _handle(point: Dictionary, key: String) -> Vector3:
	if point.has(key):
		return Vector3(float(point[key][0]), float(point[key][1]), float(point[key][2]))
	if key == "handleOut" and point.has("handleIn"):
		return -_handle(point, "handleIn")
	return Vector3.ZERO

static func _set_handle(end: Dictionary, handle: Vector3) -> void:
	end.point["handleOut" if end.index == 0 else "handleIn"] = [handle.x, handle.y, handle.z]

static func _end_label(end: Dictionary) -> String:
	return "track %d %s" % [end.num, "start" if end.index == 0 else "end"]

static func _degrees(a: Vector3, b: Vector3) -> float:
	return rad_to_deg(a.angle_to(b))

static func _has_metadata(point: Dictionary) -> bool:
	for key: Variant in point.keys():
		if not GEOMETRY_KEYS.has(str(key)):
			return true
	return false

static func _pos(point: Dictionary) -> Vector3:
	return Vector3(float(point.pos[0]), float(point.pos[1]), float(point.pos[2]))

static func _flat(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)
#endregion
