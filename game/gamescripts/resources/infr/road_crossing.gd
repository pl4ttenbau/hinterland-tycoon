## A crossing of roads, covered by one flat patch: three or more road ends at one node, or roads
## passing through where others end (a T at another road's middle, or an X).
##
## Without it, every road strip runs to the node and they all overlap there: textures flicker and
## don't line up, and the strips' square ends stick out across each other. With it:
## - every road END stops where its strip, shoulders included, no longer overlaps another road's
##   drivable strip (end_trim(), stored as RoadData.start_corner_trim/end_corner_trim, the same
##   mechanism as the rounded corners; RoadWay3D draws the shortened mesh);
## - roads PASSING THROUGH stay whole: cutting a hole into the middle of a mesh would need two mesh
##   sections, and the patch can simply lie on top of them;
## - a patch covers the middle: the convex hull of each shortened end's two edge points and of edge
##   points along the passing roads (outline()), drawn by RoadCrossing3D;
## - a shoulder ring runs round the patch wherever no road continues beyond its edge
##   (shoulder_runs()), so the patch does not end in a bare edge above the terrain.
##
## Every outline point carries the road surface height where it lies, so the patch follows a crossing
## on a slope instead of floating above or sinking into the roads at its edges. Everything is lifted
## by LIFT so it covers the passing roads without flickering.
##
## Runtime data only, rebuilt from the roads and never saved.
class_name RoadCrossing extends RefCounted

## How much wider the visible road mesh is than its drivable part, on each side (grass shoulders in
## the tile). An end must stop where its shoulders, not just its asphalt, clear the other roads.
const SHOULDER: float = 0.75
## Steps in which end_trim() moves the cross-section outward, in metres.
const TRIM_STEP: float = 0.25
## Longest trim, in metres; also capped at MAX_ROAD_SHARE of the road. Very acute crossings may keep
## some overlap past this rather than losing most of a short road.
const MAX_TRIM: float = 15.0
const MAX_ROAD_SHARE: float = 0.4
## Height of the patch above the road surface, in metres: enough to win over the passing roads'
## surface without flickering, too little to see as a step or feel as a bump.
const LIFT: float = 0.02
## Default surface height above the road curve, when a road type is unknown (see TramTrackData).
const DEFAULT_SURFACE_HEIGHT: float = 0.18
## How far beyond an outline edge shoulder_runs() looks for a road, in metres: just outside, so a
## road that starts a little further out still leaves room for the ring.
const EDGE_PROBE: float = 0.1

## The meeting this crossing covers.
var meeting: RoadMeeting

static func of(crossing_meeting: RoadMeeting) -> RoadCrossing:
	var crossing := RoadCrossing.new()
	crossing.meeting = crossing_meeting
	return crossing

#region Trims
## How far the road at `end` must stop short of the crossing: the first distance (in TRIM_STEP steps)
## at which its whole cross-section, shoulders included, lies outside every other road's drivable
## strip. Other ends count as strips from the node outwards (rays), passing roads as whole lines.
## Measured on straight lines along each road's direction at the node, which is close enough within
## the few metres a crossing spans.
func end_trim(end: RoadEnd) -> float:
	var centre: Vector2 = _flat(self.meeting.position)
	var along: Vector2 = _flat(end.away()).normalized()
	var side := Vector2(-along.y, along.x)
	var reach: float = RoadJoints.half_width(end.road) + SHOULDER
	var others: Array[Dictionary] = self._other_strips(end)
	var limit: float = minf(MAX_TRIM, end.road.length() * MAX_ROAD_SHARE)
	var distance: float = TRIM_STEP
	while distance < limit:
		var clear: bool = true
		for step: int in 5:
			var point: Vector2 = centre + along * distance + side * lerpf(-reach, reach, step / 4.0)
			for strip: Dictionary in others:
				if _inside(point, centre, strip):
					clear = false
					break
			if not clear:
				break
		if clear:
			return distance
		distance += TRIM_STEP
	return limit

## The drivable strips of every road at the crossing except `skip`'s: {"dir", "half", "ray"}.
func _other_strips(skip: RoadEnd) -> Array[Dictionary]:
	var strips: Array[Dictionary] = []
	for other: RoadEnd in self.meeting.ends:
		if other.is_end_of(skip.road.num, skip.at_last):
			continue
		strips.append({"dir": _flat(other.away()).normalized(), "half": RoadJoints.half_width(other.road), "ray": true})
	for node: RoadNode in self.meeting.through:
		strips.append({"dir": _flat(passing_direction(node)), "half": RoadJoints.half_width(node.parent_line as RoadData), "ray": false})
	return strips

## Whether `point` lies on a strip through `centre`: within its half width of its centreline and, for
## a ray, not behind the node.
static func _inside(point: Vector2, centre: Vector2, strip: Dictionary) -> bool:
	var offset: Vector2 = point - centre
	var dir: Vector2 = strip.dir
	if absf(offset.cross(dir)) > float(strip.half):
		return false
	return not strip.ray or offset.dot(dir) >= 0.0
#endregion

#region Outline
## The patch outline: the convex hull (in plan view) of each end's two edge points where it stops,
## and of edge points along each passing road as far out as the furthest end stops, each at the road
## surface height there plus LIFT. In counter-clockwise order seen from above, i.e. around +Y.
## Uses the trims stored on the roads, so call it after RoadJoints.align().
func outline() -> Array[Vector3]:
	var points: Array[Vector3] = []
	for source: Dictionary in self._outline_points():
		points.append(source.point)
	return convex_hull(points)

## The stretches of the outline that need a shoulder (RoadMeshBuilder.ring()): every run of outline
## edges with no road just outside it. Edges across a road's mouth, or along a passing road (whose own
## shoulder lies there), are left out. Each run: {"points": Array[Vector3] in outline order, "start_side"
## and "end_side": the outward side direction of the road its first and last point lie on (horizontal
## unit vectors, ZERO when unknown)}, so the ring can turn to meet that road's shoulder face to face.
## A crossing with no road beside any edge gives one closed run (first point repeated at the end).
func shoulder_runs() -> Array[Dictionary]:
	var sources: Array[Dictionary] = self._outline_points()
	var hull: Array[Vector3] = outline()
	var count: int = hull.size()
	var runs: Array[Dictionary] = []
	if count < 3:
		return runs
	var open: Array[bool] = self._open_edges(hull)
	var first_closed: int = open.find(false)
	if first_closed < 0:
		var loop: Array[Vector3] = hull.duplicate()
		loop.append(hull[0])
		runs.append({"points": loop, "start_side": Vector3.ZERO, "end_side": Vector3.ZERO})
		return runs
	var current: Array[Vector3] = []
	# Start after a closed edge, so no run is split at the end of the list.
	for step: int in count:
		var index: int = (first_closed + 1 + step) % count
		if open[index]:
			if current.is_empty():
				current.append(hull[index])
			current.append(hull[(index + 1) % count])
		elif not current.is_empty():
			runs.append(_run(current, sources))
			current = []
	if not current.is_empty():
		runs.append(_run(current, sources))
	return runs

## The outline edges with a road just outside them (the road mouths and the cuts across passing
## roads), each as [from, to] in outline order. The patch lies LIFT above those roads, so along these
## edges it hangs a skirt down to them (RoadCrossing3D.build_mesh()); without it the 2 cm step shows
## as a dark slit when seen from the lower road. The other edges get the shoulder ring instead.
func skirt_edges() -> Array[Array]:
	var hull: Array[Vector3] = outline()
	var count: int = hull.size()
	var edges: Array[Array] = []
	if count < 3:
		return edges
	var open: Array[bool] = self._open_edges(hull)
	for index: int in count:
		if not open[index]:
			edges.append([hull[index], hull[(index + 1) % count]])
	return edges

## For each edge of `hull` (from point i to i + 1): true when no road lies just outside it.
func _open_edges(hull: Array[Vector3]) -> Array[bool]:
	var open: Array[bool] = []
	for index: int in hull.size():
		open.append(not self._road_outside(hull[index], hull[(index + 1) % hull.size()]))
	return open

## A run of `points` with the road sides of its two ends, looked up in `sources`.
static func _run(points: Array[Vector3], sources: Array[Dictionary]) -> Dictionary:
	return {"points": points, "start_side": _side_of(points[0], sources), "end_side": _side_of(points[-1], sources)}

static func _side_of(point: Vector3, sources: Array[Dictionary]) -> Vector3:
	for source: Dictionary in sources:
		if (source.point as Vector3).is_equal_approx(point):
			return source.side
	return Vector3.ZERO

## Whether a road lies just outside the outline edge from `a` to `b` (EDGE_PROBE beyond its middle):
## within a road's drivable width plus shoulder top, beyond where an ending road stops.
func _road_outside(a: Vector3, b: Vector3) -> bool:
	var along: Vector2 = _flat(b - a)
	if along.is_zero_approx():
		return true
	# Outward is to the right of a counter-clockwise outline: (x, z) turned to (-z, x).
	var outward := Vector2(-along.y, along.x).normalized()
	var probe: Vector2 = (_flat(a) + _flat(b)) / 2.0 + outward * EDGE_PROBE
	var offset: Vector2 = probe - _flat(self.meeting.position)
	for end: RoadEnd in self.meeting.ends:
		var dir: Vector2 = _flat(end.away()).normalized()
		var reach: float = RoadJoints.half_width(end.road) + RoadMeshBuilder.SHOULDER_WIDTH
		if absf(offset.cross(dir)) <= reach and offset.dot(dir) >= end.road.corner_trim(end.at_last):
			return true
	for node: RoadNode in self.meeting.through:
		var reach: float = RoadJoints.half_width(node.parent_line as RoadData) + RoadMeshBuilder.SHOULDER_WIDTH
		if absf(offset.cross(_flat(passing_direction(node)))) <= reach:
			return true
	return false

## The points outline() takes the hull of, each with the outward side of its road:
## {"point": Vector3, "side": Vector3 (horizontal unit vector away from the road's centreline)}.
func _outline_points() -> Array[Dictionary]:
	var points: Array[Dictionary] = []
	var reach_out: float = 0.0
	for end: RoadEnd in self.meeting.ends:
		var trim: float = end.road.corner_trim(end.at_last)
		reach_out = maxf(reach_out, trim)
		var curve: Curve3D = end.road.ensure_curve()
		var length: float = curve.get_baked_length()
		var at: float = clampf(length - trim if end.at_last else trim, 0.0, length)
		var stop: Vector3 = curve.sample_baked(at, true) + Vector3.UP * (surface_height(end.road) + LIFT)
		# Square to the curve right where the road stops, exactly like the road mesh's cut end
		# (RoadMeshBuilder.side_at()); the direction over the last metres (end.away()) differs on a
		# curving road and left a wedge-shaped gap between the road's end and the patch. Pointing to
		# the road's left at its first node and its right at its last, as before.
		var side: Vector3 = _square_side(curve, at, Vector3.UP.cross(end.away()))
		points.append({"point": stop + side * RoadJoints.half_width(end.road), "side": side})
		points.append({"point": stop - side * RoadJoints.half_width(end.road), "side": -side})
	for node: RoadNode in self.meeting.through:
		var road: RoadData = node.parent_line as RoadData
		var curve: Curve3D = road.ensure_curve()
		var length: float = curve.get_baked_length()
		var reach: float = maxf(reach_out, RoadJoints.half_width(road) * 2.0)
		var rough: Vector3 = Vector3.UP.cross(passing_direction(node))
		for direction: float in [-1.0, 1.0]:
			var at: float = clampf(node.offset() + direction * reach, 0.0, length)
			var pos: Vector3 = curve.sample_baked(at, true) + Vector3.UP * (surface_height(road) + LIFT)
			# The road's own edge there, also where it curves away from the node.
			var side: Vector3 = _square_side(curve, at, rough)
			points.append({"point": pos + side * RoadJoints.half_width(road), "side": side})
			points.append({"point": pos - side * RoadJoints.half_width(road), "side": -side})
	return points

## Horizontal unit vector square to `curve` at `at`, as the road mesh's cross-section there
## (RoadMeshBuilder.side_at()), turned to the same side as `rough`; `rough` itself (normalised) where
## the curve has no horizontal direction.
static func _square_side(curve: Curve3D, at: float, rough: Vector3) -> Vector3:
	var exact: Vector3 = RoadMeshBuilder.side_at(curve, at)
	if exact.is_zero_approx():
		return rough.normalized()
	return exact if exact.dot(rough) >= 0.0 else -exact

## The centre of the patch: the node, at the highest surface of the roads there plus LIFT. The patch
## is a fan of triangles from here to the outline.
func centre() -> Vector3:
	var height: float = 0.0
	for end: RoadEnd in self.meeting.ends:
		height = maxf(height, surface_height(end.road))
	for node: RoadNode in self.meeting.through:
		height = maxf(height, surface_height(node.parent_line as RoadData))
	return self.meeting.position + Vector3.UP * (height + LIFT)

## Where the patch's texture comes from: the widest road's own texture, continued over the crossing
## as if that road ran on through it. {"road": RoadData, "origin": Vector3 (the meeting position),
## "forward": Vector3 (horizontal unit vector, the road's curve direction there), "distance": float
## (how far along the road's curve the origin is)}. Empty if the widest road is not found.
func texture_frame() -> Dictionary:
	var road: RoadData = self.widest_road()
	for node: RoadNode in self.meeting.through:
		if node.parent_line == road:
			return {"road": road, "origin": self.meeting.position, "forward": passing_direction(node), "distance": node.offset()}
	for end: RoadEnd in self.meeting.ends:
		if end.road == road:
			# away() points into the road: along the curve at its first node, against it at its last.
			var forward: Vector3 = -end.away() if end.at_last else end.away()
			forward.y = 0.0
			return {"road": road, "origin": self.meeting.position, "forward": forward.normalized(),
				"distance": road.length() if end.at_last else 0.0}
	return {}

## The road whose look the patch takes: the widest one at the crossing (the main road, usually).
func widest_road() -> RoadData:
	var widest: RoadData = null
	var roads: Array[RoadData] = []
	for end: RoadEnd in self.meeting.ends:
		roads.append(end.road)
	for node: RoadNode in self.meeting.through:
		roads.append(node.parent_line as RoadData)
	for road: RoadData in roads:
		if widest == null or RoadJoints.half_width(road) > RoadJoints.half_width(widest):
			widest = road
	return widest
#endregion

#region Helpers
## Horizontal unit direction of a passing road at its node, in node order.
static func passing_direction(node: RoadNode) -> Vector3:
	var road: RoadData = node.parent_line as RoadData
	var curve: Curve3D = road.ensure_curve()
	var length: float = curve.get_baked_length()
	var at: float = node.offset()
	var along: Vector3 = curve.sample_baked(minf(at + 0.5, length), true) - curve.sample_baked(maxf(at - 0.5, 0.0), true)
	along.y = 0.0
	return along.normalized() if not along.is_zero_approx() else Vector3.FORWARD

## Height of the road's surface above its curve (the road type's mesh height).
static func surface_height(road: RoadData) -> float:
	var definition: RoadType = road.get_road_type()
	return definition.mesh_height_metres if definition != null else DEFAULT_SURFACE_HEIGHT

static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)

## Convex hull of `points` in plan view (x, z), keeping their heights; Andrew's monotone chain.
## Counter-clockwise seen from above: turning from +X towards -Z, which is around +Y in Godot.
static func convex_hull(points: Array[Vector3]) -> Array[Vector3]:
	var sorted: Array[Vector3] = points.duplicate()
	sorted.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x < b.x or (a.x == b.x and a.z < b.z))
	if sorted.size() < 3:
		return sorted
	var lower: Array[Vector3] = []
	for point: Vector3 in sorted:
		while lower.size() >= 2 and _turn(lower[-2], lower[-1], point) <= 0.0:
			lower.pop_back()
		lower.append(point)
	var upper: Array[Vector3] = []
	for index: int in range(sorted.size() - 1, -1, -1):
		var point: Vector3 = sorted[index]
		while upper.size() >= 2 and _turn(upper[-2], upper[-1], point) <= 0.0:
			upper.pop_back()
		upper.append(point)
	lower.pop_back()
	upper.pop_back()
	lower.append_array(upper)
	return lower

## > 0 when a → b → c turns counter-clockwise seen from above (around +Y).
static func _turn(a: Vector3, b: Vector3, c: Vector3) -> float:
	# In x/z with +Y up, counter-clockwise from above means the cross product's y is positive:
	# (b - a) × (c - a) has y = dz1·dx2 - dx1·dz2.
	return (b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z)
#endregion

func _to_string() -> String:
	return "RoadCrossing(%s)" % self.meeting
