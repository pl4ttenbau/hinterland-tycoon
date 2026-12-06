## Makes two roads that meet at a joint leave the shared node along one line, so their meshes join
## without a seam, at straight joints and at corners alike.
##
## The problem: every road is its own mesh strip (RoadWay3D), cut square at its ends, square to the
## curve's direction there. When two roads at a joint end in different directions, the two cut faces
## are tilted against each other: a wedge-shaped gap opens on the outside of the bend and the strips
## overlap on the inside, where the textures flicker and don't line up.
##
## The fix: give both ends one shared direction, halfway between the two (RoadData.start_heading/
## end_heading become end handles of the curves). Both cut faces then lie on the same cross-section
## and the strips meet exactly.
##
## The price: the joint node stays where it is, so each road must already arrive there turned by
## half the bend, and swings slightly outward just before the joint. A longer end handle swings
## further, a shorter one turns tighter. Each end gets the shortest of HANDLE_LENGTHS that doesn't
## turn tighter than the road is wide (MIN_RADIUS_MARGIN), so the swing stays small: about 0.2 m at
## 10°, 0.5–0.7 m at 30° (more on long straight segments, whose far handle pulls the turn tight).
## Ends where even the longest allowed handle would fold the mesh's inner edge (a node right next to
## the joint) keep their seam: a seam looks better than a folded road.
##
## Only up to MAX_BEND. At a 90° corner the swing would be about 2 m, a visible bulge. Sharper
## corners are rounded on the inside instead: both roads stop short (RoadData.start_corner_trim/
## end_corner_trim) and a RoadCorner bridges the gap, see there. A corner whose rounded line would turn
## tighter than the road is wide (a hairpin, or roads too short for the clearance) keeps its seam.
## Crossings of three or more roads (or roads passing through) get a patch instead: their road ends
## stop where they clear the other roads and RoadCrossing3D covers the middle, see RoadCrossing.
##
## Side effect on trams: tram tracks copy the road curve (TramTrackData.build_curve()), so they make
## the same small swing; their corner pieces start at 3° (TramTrackNetwork.CORNER_MIN_BEND_DEGREES)
## and still handle the rest.
##
## Pure data: works on RoadData only, no views. Views follow by themselves, since RoadWay3D redraws
## on RoadData.curve_built (roads whose corner trims changed are rebuilt for that). The corner pieces
## are views of their own, spawned by RoadsLoader from corners().
class_name RoadJoints extends RefCounted

## Joints bending up to this much get a shared end direction.
const MAX_BEND: float = deg_to_rad(30.0)
## End handle lengths to try, shortest first, in metres. Each is still capped by the road's own
## segment (RoadData._end_handle()).
const HANDLE_LENGTHS: Array[float] = [2.0, 3.0, 4.0, 6.0, 8.0]
## The tightest turn near a joint must be at least half the road's drivable width plus this, in metres:
## the visible mesh is a little wider than the drivable part (shoulders), and a turn just wider than
## the half width still pinches the inner edge.
const MIN_RADIUS_MARGIN: float = 1.0
## Width used when a road's type is unknown (tests, broken data): the widest road type, rural_road.
const DEFAULT_WIDTH: float = 5.5
## Spacing of the samples when looking for the tightest turn near a joint, in metres.
const RADIUS_SAMPLE_STEP: float = 0.25

## Set the end headings and corner trims of `roads` from their joints and rebuild the curves that
## changed. Clears both first, so it can run again after the network changed (a road split, erased or
## added) without old joints sticking. Returns how many joints were aligned or rounded.
static func align(roads: Array[RoadData]) -> int:
	# Measure the roads' own directions, not ones a previous run imposed. Remember the old trims: a
	# road whose trims change must redraw although its curve doesn't (see the end).
	var old_trims: Dictionary = {}
	var old_textures: Dictionary = {}
	for road: RoadData in roads:
		old_trims[road] = Vector2(road.start_corner_trim, road.end_corner_trim)
		old_textures[road] = [road.texture_offset, road.texture_reversed]
		road.start_corner_trim = 0.0
		road.end_corner_trim = 0.0
		if road.has_headings():
			road.start_heading = Vector3.ZERO
			road.end_heading = Vector3.ZERO
			road.start_handle_length = 0.0
			road.end_handle_length = 0.0
			road.build_curve()
	var aligned: int = 0
	var meetings: Array[RoadMeeting] = RoadMeeting.find_all(roads)
	for meeting: RoadMeeting in meetings:
		if meeting.kind() == RoadMeeting.Kind.CROSSING:
			_trim_crossing(meeting)
			aligned += 1
			continue
		if meeting.bend() > MAX_BEND:
			aligned += 1 if _round_corner(meeting) else 0
			continue
		var first: RoadEnd = meeting.ends[0]
		var second: RoadEnd = meeting.ends[1]
		# The direction of travel from the first road into the second. The two roads leave the node
		# away from each other; their difference points along the line halfway between them.
		var through: Vector3 = (second.away() - first.away()).normalized()
		if through.is_zero_approx():
			continue
		if not _fit(first, -through) or not _fit(second, through):
			_set_heading(first, Vector3.ZERO)
			_set_heading(second, Vector3.ZERO)
			first.road.build_curve()
			second.road.build_curve()
			continue
		aligned += 1
	# With the curves and trims final, lay the textures along the chains.
	chain_textures(roads, meetings)
	# Views redraw on curve_built and read the trims then. A road whose trims or texture changed must
	# redraw, and so must every trimmed road: a rebuild above (clearing a heading at its other end) may
	# have drawn it while its trims were briefly cleared.
	for road: RoadData in roads:
		if road.has_corner_trims() or old_trims[road] != Vector2(road.start_corner_trim, road.end_corner_trim) \
				or old_textures[road] != [road.texture_offset, road.texture_reversed]:
			road.build_curve()
	return aligned

## Lay the texture along chains of roads joined end to end, so it carries on across every joint
## instead of starting again: sets each road's texture_offset and texture_reversed. Without it the
## pattern jumps where one road ends and the next begins, which shows as a seam across cobbles.
##
## Walks each group of joined roads from its first road in `roads` (texture from 0, along the curve):
## the next road continues at the texture position where this one stops, plus the rounded corner's
## length between them (RoadCorner3D draws that piece with the same running position), and runs the
## same way, reversed if the next road is drawn the other way round. Crossings are not followed:
## their patch covers the ends, so a jump there doesn't show. Closing a loop leaves one jump.
## `meetings`: RoadMeeting.find_all(roads), passed in because align() has them already.
static func chain_textures(roads: Array[RoadData], meetings: Array[RoadMeeting]) -> void:
	# Each road's joints: [its own end, the other road's end].
	var links: Dictionary = {}
	for meeting: RoadMeeting in meetings:
		if meeting.kind() != RoadMeeting.Kind.JOINT or meeting.ends[0].road == meeting.ends[1].road:
			continue
		(links.get_or_add(meeting.ends[0].road, []) as Array).append([meeting.ends[0], meeting.ends[1]])
		(links.get_or_add(meeting.ends[1].road, []) as Array).append([meeting.ends[1], meeting.ends[0]])
	for road: RoadData in roads:
		road.texture_offset = 0.0
		road.texture_reversed = false
	var placed: Dictionary = {}
	for first: RoadData in roads:
		if placed.has(first):
			continue
		placed[first] = true
		var queue: Array[RoadData] = [first]
		while not queue.is_empty():
			var road: RoadData = queue.pop_front()
			for link: Array in links.get(road, []):
				var other: RoadEnd = link[1]
				if placed.has(other.road):
					continue
				_continue_texture(link[0], other)
				placed[other.road] = true
				queue.append(other.road)

## Place the texture of `into`'s road so it carries on from `out_of`'s road (already placed) across
## their joint, and across the rounded corner between them if there is one.
static func _continue_texture(out_of: RoadEnd, into: RoadEnd) -> void:
	var rate: float = out_of.texture_rate()
	var gap: float = 0.0
	var corner: RoadCorner = RoadCorner.between(out_of, into)
	if corner != null:
		gap = corner.curve_from(out_of).get_baked_length()
	var arriving: float = out_of.road.texture_at(out_of.stop_distance()) + rate * gap
	var road: RoadData = into.road
	# Entering through the first node runs along the curve, through the last against it; the texture
	# must keep growing (or shrinking) the same way as before the joint.
	var entering: float = -1.0 if into.at_last else 1.0
	road.texture_reversed = entering * rate < 0.0
	var stop: float = into.stop_distance()
	road.texture_offset = arriving - (-stop if road.texture_reversed else stop)

## Let both roads of a sharp corner stop short so a RoadCorner can round it. false, leaving the
## corner as it is, when the rounded line would turn tighter than the wider road allows.
static func _round_corner(meeting: RoadMeeting) -> bool:
	var first: RoadEnd = meeting.ends[0]
	var second: RoadEnd = meeting.ends[1]
	if first.road == second.road:
		return false # A loop closing on itself; its two ends can't both stop short of one node.
	var bend: float = meeting.bend()
	var shorter: float = minf(first.road.length(), second.road.length())
	var trim: float = RoadCorner.clearance(bend, shorter)
	var needed: float = maxf(half_width(first.road), half_width(second.road)) + MIN_RADIUS_MARGIN
	if trim <= 0.0 or RoadCorner.radius_for(bend, trim) < needed:
		return false
	_set_corner_trim(first, trim)
	_set_corner_trim(second, trim)
	return true

## Let every road end at a crossing stop where it clears the other roads (RoadCrossing.end_trim());
## the crossing's patch covers the rest. Roads passing through stay whole.
static func _trim_crossing(meeting: RoadMeeting) -> void:
	var crossing: RoadCrossing = RoadCrossing.of(meeting)
	var trims: Array[float] = []
	# All trims from the untrimmed roads first; end_trim() reads directions only, but keep it obvious.
	for end: RoadEnd in meeting.ends:
		trims.append(crossing.end_trim(end))
	for index: int in meeting.ends.size():
		_set_corner_trim(meeting.ends[index], trims[index])

## The crossings of `roads`, each covered by a patch (RoadCrossing3D). Their road ends' trims are set
## by align().
static func crossings(roads: Array[RoadData]) -> Array[RoadCrossing]:
	var found: Array[RoadCrossing] = []
	for meeting: RoadMeeting in RoadMeeting.find_all(roads):
		if meeting.kind() == RoadMeeting.Kind.CROSSING:
			found.append(RoadCrossing.of(meeting))
	return found

## The rounded corners of `roads`, as set up by align(): every joint whose two ends stop short.
static func corners(roads: Array[RoadData]) -> Array[RoadCorner]:
	var found: Array[RoadCorner] = []
	for meeting: RoadMeeting in RoadMeeting.find_all(roads):
		if meeting.kind() != RoadMeeting.Kind.JOINT:
			continue
		var corner: RoadCorner = RoadCorner.between(meeting.ends[0], meeting.ends[1])
		if corner != null:
			found.append(corner)
	return found

static func _set_corner_trim(end: RoadEnd, trim: float) -> void:
	if end.at_last:
		end.road.end_corner_trim = trim
	else:
		end.road.start_corner_trim = trim

## Point `end` along `heading` with the shortest handle that doesn't fold the road, and rebuild its
## curve. false if every length folds.
static func _fit(end: RoadEnd, heading: Vector3) -> bool:
	_set_heading(end, heading)
	for length: float in HANDLE_LENGTHS:
		_set_handle_length(end, length)
		end.road.build_curve()
		if not _folds(end):
			return true
	return false

static func _set_handle_length(end: RoadEnd, length: float) -> void:
	if end.at_last:
		end.road.end_handle_length = length
	else:
		end.road.start_handle_length = length

## Whether the road turns too tightly for its width near this end (see MIN_RADIUS_MARGIN).
static func _folds(end: RoadEnd) -> bool:
	return min_radius_near(end, RoadData.MAX_END_HANDLE * 2.0) < half_width(end.road) + MIN_RADIUS_MARGIN

## Half the road's drivable width, from its road type.
static func half_width(road: RoadData) -> float:
	var type: RoadType = road.get_road_type()
	var width: float = type.drivable_width_metres if type != null and type.drivable_width_metres > 0.0 else DEFAULT_WIDTH
	return width / 2.0

## The tightest horizontal turning radius within `span` metres of a road end, in metres (INF where
## the road is straight). From the circle through each three neighbouring samples: radius =
## a·b·c / (4·area) for a triangle with sides a, b, c. Horizontal only, since the mesh folds sideways.
static func min_radius_near(end: RoadEnd, span: float) -> float:
	var curve: Curve3D = end.road.ensure_curve()
	var length: float = curve.get_baked_length()
	var reach: float = minf(span, length)
	var samples: Array[Vector2] = []
	var offset: float = 0.0
	while offset <= reach:
		var at: float = length - offset if end.at_last else offset
		var pos: Vector3 = curve.sample_baked(at, true)
		samples.append(Vector2(pos.x, pos.z))
		offset += RADIUS_SAMPLE_STEP
	var tightest: float = INF
	for index: int in range(1, samples.size() - 1):
		var a: Vector2 = samples[index - 1]
		var b: Vector2 = samples[index]
		var c: Vector2 = samples[index + 1]
		var twice_area: float = absf((b - a).cross(c - a))
		if twice_area < 1e-9:
			continue
		tightest = minf(tightest, a.distance_to(b) * b.distance_to(c) * c.distance_to(a) / (2.0 * twice_area))
	return tightest

## Set (or with ZERO clear) the heading at `end`; clearing also drops its handle length.
static func _set_heading(end: RoadEnd, heading: Vector3) -> void:
	if end.at_last:
		end.road.end_heading = heading
	else:
		end.road.start_heading = heading
	if heading == Vector3.ZERO:
		_set_handle_length(end, 0.0)
