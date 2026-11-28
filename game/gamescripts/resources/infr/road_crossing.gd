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
##   points along the passing roads (outline()), drawn by RoadCrossing3D.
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
	var reach_out: float = 0.0
	for end: RoadEnd in self.meeting.ends:
		var trim: float = end.road.corner_trim(end.at_last)
		reach_out = maxf(reach_out, trim)
		var curve: Curve3D = end.road.ensure_curve()
		var length: float = curve.get_baked_length()
		var at: float = clampf(length - trim if end.at_last else trim, 0.0, length)
		var stop: Vector3 = curve.sample_baked(at, true) + Vector3.UP * (surface_height(end.road) + LIFT)
		var side: Vector3 = Vector3.UP.cross(end.away()).normalized() * RoadJoints.half_width(end.road)
		points.append(stop + side)
		points.append(stop - side)
	for node: RoadNode in self.meeting.through:
		var road: RoadData = node.parent_line as RoadData
		var curve: Curve3D = road.ensure_curve()
		var length: float = curve.get_baked_length()
		var reach: float = maxf(reach_out, RoadJoints.half_width(road) * 2.0)
		for direction: float in [-1.0, 1.0]:
			var at: float = clampf(node.offset() + direction * reach, 0.0, length)
			var pos: Vector3 = curve.sample_baked(at, true) + Vector3.UP * (surface_height(road) + LIFT)
			var side: Vector3 = Vector3.UP.cross(passing_direction(node)).normalized() * RoadJoints.half_width(road)
			points.append(pos + side)
			points.append(pos - side)
	return convex_hull(points)

## The centre of the patch: the node, at the highest surface of the roads there plus LIFT. The patch
## is a fan of triangles from here to the outline.
func centre() -> Vector3:
	var height: float = 0.0
	for end: RoadEnd in self.meeting.ends:
		height = maxf(height, surface_height(end.road))
	for node: RoadNode in self.meeting.through:
		height = maxf(height, surface_height(node.parent_line as RoadData))
	return self.meeting.position + Vector3.UP * (height + LIFT)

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
