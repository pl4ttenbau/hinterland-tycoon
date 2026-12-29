## Temporary driving geometry in world metres, independent of vehicle physics.
## Stores an already chosen road sequence. Pathfinding, stop actions and endpoint
## U-turn decisions belong to the itinerary executor and its planning helpers.
## Reverse the first road with backwards=true; subsequent roads orient to its exit.
class_name RoadVehicleRoute extends RefCounted

const JOIN_TOLERANCE: float = 0.1
const SAMPLE_SPACING: float = 0.75
const BEND_SAMPLE_SPACING: float = 2.0
const MIN_CORNER_SPEED: float = 1.5
## Room in metres kept between the vehicle's side and the edge of the drivable strip, so a lane never
## puts wheels on the shoulder or over an embankment.
const LANE_EDGE_MARGIN: float = 0.1
## Below this offset in metres a road has no room for two of these vehicles side by side: it is
## single-lane for them and they keep to the centre (passing there is a later step, lanes plan 6).
const MIN_LANE_OFFSET: float = 0.5
## Upper bound in metres for any lane offset (a quarter of the widest road type, 5.5 m, rounded up),
## for checks that measure from the centre line, like reaching a stop.
const MAX_LANE_OFFSET: float = 1.5
## How far in metres a shifted point must get ahead of the last kept one, along the driving direction,
## to be kept (see keep_right()). Small against SAMPLE_SPACING, so straights and gentle bends keep
## every point.
const MIN_FORWARD_STEP: float = 0.05
## Ground probes for lanes (see _probe_lane()) look this far above and below a point, in metres.
const PROBE_REACH: float = 3.0
## How many hits a probe looks past before giving up (rails, vehicles, bridges above the road).
const PROBE_HITS: int = 4
## How far above or below the road curve its surface may lie for a probe to count it, in metres. The
## surface is a mesh height (0.13-0.18 m) above the curve; the band leaves room for crossing patches
## and slopes but not for a different road on another level.
const ROAD_SURFACE_BAND: float = 0.6

## Places where a lane was already pulled in and warned about, so a vehicle driving a line lap after
## lap logs each place once per session. Keys are positions rounded to whole metres.
static var _warned_places: Dictionary = {}

## World-space samples consumed by steering; source roads keep their own curves.
var curve: Curve3D
## Vehicle-specific progress in metres, preserved while the player takes control.
var progress: float = 0.0
var _paths: Array[Path3D] = []
## Half the driving vehicle's width in metres, or a negative value for no lanes. When set, the path
## built by assign_segments() keeps to the right-hand lane of each road (right-hand traffic, like
## the trams), so vehicles driving a road both ways pass each other instead of meeting head-on.
## RoadVehicle3D sets it before every assignment; the legacy assign() always drives the centre.
var vehicle_half_width: float = -1.0

## Build partial-road segments in either direction, retaining live infrastructure references.
## Depot arrivals trim the end in world metres to stay outside the building.
## Where one segment leaves a road at a rounded corner and the next enters the other road of that
## corner (RoadCorner), both are cut back by the corner's trim and the rounded line is driven in
## between: the corner as drawn (RoadCorner3D), not the sharp node the roads' curves still meet at,
## which lies outside the drawn road.
func assign_segments(segments: Array[Dictionary], end_trim: float = 0.0) -> bool:
	var candidate := Curve3D.new()
	var paths: Array[Path3D] = []
	for segment: Dictionary in segments:
		if not _is_usable_path(segment.path):
			return false
	# Copies, so cutting back for corners doesn't change the caller's segments.
	var cut: Array[Dictionary] = []
	for segment: Dictionary in segments:
		cut.append(segment.duplicate())
	# Per joining point: the corner there (or null) and the end the route leaves it from, read before
	# _corner_between() cuts the segment back so that its offset no longer lies at the road end.
	var corners: Array[RoadCorner] = []
	var leaving_ends: Array[RoadEnd] = []
	for index: int in range(cut.size() - 1):
		leaving_ends.append(_end_of(cut[index], false))
		corners.append(_corner_between(cut[index], cut[index + 1]))
	# The lane offset of each road, and per centre-line sample the offset it gets shifted by.
	var lanes: Array[float] = []
	for segment: Dictionary in cut:
		lanes.append(_lane_of(segment.path))
	var shifts := PackedFloat32Array()
	for index: int in range(cut.size()):
		var segment: Dictionary = cut[index]
		var path: Path3D = segment.path
		var length: float = absf(float(segment.to) - float(segment.from))
		var count: int = maxi(1, ceili(length / SAMPLE_SPACING))
		for step: int in range(count + 1):
			var offset: float = lerpf(float(segment.from), float(segment.to), float(step) / count)
			if _add_sample(candidate, path.to_global(path.curve.sample_baked(offset))):
				shifts.append(lanes[index])
		if index < corners.size() and corners[index] != null:
			var corner: RoadCorner = corners[index]
			var rounded: Curve3D = corner.curve_from(leaving_ends[index])
			# A corner joins two roads: its lane must fit the narrower one.
			var corner_lane: float = minf(lanes[index], lanes[index + 1])
			for point: int in rounded.point_count:
				if _add_sample(candidate, rounded.get_point_position(point)):
					shifts.append(corner_lane)
		paths.append(path)
	if candidate.point_count < 2:
		return false
	candidate = keep_right(candidate, shifts, _space_of(paths))
	if candidate.get_baked_length() <= end_trim:
		return false
	if end_trim > 0.0:
		candidate = _trim_end(candidate, end_trim)
	curve = candidate
	_paths = paths
	progress = 0.0
	return true

## Append a sample unless it repeats the last one (segments share their joining points). True when
## it was added, so callers can keep a per-sample list in step.
static func _add_sample(candidate: Curve3D, point: Vector3) -> bool:
	if candidate.point_count == 0 or candidate.get_point_position(candidate.point_count - 1).distance_to(point) > 0.001:
		candidate.add_point(point)
		return true
	return false

## How far right of a road's centre line a vehicle drives, in metres: the middle of the right half
## (a quarter of the drivable width), but pulled in so the vehicle's side stays LANE_EDGE_MARGIN
## inside the edge. 0 (keep to the centre) when that leaves less than MIN_LANE_OFFSET, i.e. the road
## is too narrow for two such vehicles to pass, or when the width or vehicle is unknown.
## Example: a 2.5 m bus gets 1.375 m on a 5.5 m road, 1.05 m on 4.8 m, and the centre on 3.6 m.
static func lane_offset(drivable_width: float, half_width: float) -> float:
	if drivable_width <= 0.0 or half_width < 0.0:
		return 0.0
	var offset: float = minf(drivable_width * 0.25, drivable_width * 0.5 - half_width - LANE_EDGE_MARGIN)
	return offset if offset >= MIN_LANE_OFFSET else 0.0

## The lane offset on the road a path belongs to, for this route's vehicle; 0 without lanes or for a
## path that is no road view (it is then driven on its centre line as before).
func _lane_of(path: Path3D) -> float:
	return lane_on(path, vehicle_half_width)

## The lane offset for a vehicle of `half_width` (negative: no lanes) on the road `path` shows; 0 for
## a path that is no road view. Also used for U-turns at road ends (RoadVehicle3D).
static func lane_on(path: Path3D, half_width: float) -> float:
	if half_width < 0.0 or not is_instance_valid(path):
		return 0.0
	var view: RoadWay3D = path.get_parent() as RoadWay3D
	if view == null or view.road == null:
		return 0.0
	var definition: RoadType = view.road.get_road_type()
	return lane_offset(definition.drivable_width_metres if definition != null else 0.0, half_width)

## A copy of `centre` with each point moved `shifts[i]` metres to the right of the driving direction,
## horizontally (heights stay those of the centre line). The direction at a point is the chord
## between its neighbours, so rounded corners shift along with the roads: a right turn becomes
## tighter, a left turn wider. Returns `centre` itself when nothing is shifted.
## Where a right turn is tighter than the shift (a crossing's short trims, a short road's capped
## corner, or a sharp join with no rounding at all) the shifted points would fold back into a small
## loop the vehicle drives backwards through. Points that don't get ahead of the last kept one in
## the driving direction are dropped instead, which leaves a slightly sharper but forward-only turn.
##
## With a physics `space`, every shifted point is also probed for road underneath (_probe_lane()), as a
## safety net for shapes the width rule can't see: lanes must never take a vehicle off the road.
static func keep_right(centre: Curve3D, shifts: PackedFloat32Array, space: PhysicsDirectSpaceState3D = null) -> Curve3D:
	var any: bool = false
	for shift: float in shifts:
		any = any or shift != 0.0
	if not any or shifts.size() != centre.point_count:
		return centre
	var result := Curve3D.new()
	result.bake_interval = centre.bake_interval
	var last: int = centre.point_count - 1
	for index: int in centre.point_count:
		var point: Vector3 = centre.get_point_position(index)
		var ahead: Vector3 = centre.get_point_position(mini(index + 1, last)) - centre.get_point_position(maxi(index - 1, 0))
		ahead.y = 0.0
		if ahead.length_squared() < 0.000001:
			result.add_point(point)
			continue
		var forward: Vector3 = ahead.normalized()
		# Forward × up points right (Godot: forward -Z, right +X).
		var right: Vector3 = forward.cross(Vector3.UP)
		var shift: float = shifts[index]
		if space != null and shift != 0.0:
			shift = _probe_lane(space, point, right, shift)
		var shifted: Vector3 = point + right * shift
		if result.point_count > 0:
			var step: Vector3 = shifted - result.get_point_position(result.point_count - 1)
			step.y = 0.0
			if step.dot(forward) < MIN_FORWARD_STEP:
				# Folding back. The end point still counts: it replaces the last kept one, so the path
				# ends beside where the road segment ends.
				if index == last and result.point_count > 1:
					result.set_point_position(result.point_count - 1, shifted)
				continue
		result.add_point(shifted)
	return result

## The rounded corner between two consecutive segments, cutting both back by its trim; null (and
## nothing cut) unless `leaving` runs out at one road end and `entering` starts at the other road's
## end of the same corner. Segments shorter than the trim keep the sharp corner: a vehicle starting
## or stopping inside the corner drives it as before.
func _corner_between(leaving: Dictionary, entering: Dictionary) -> RoadCorner:
	var out_end: RoadEnd = _end_of(leaving, false)
	var in_end: RoadEnd = _end_of(entering, true)
	if out_end == null or in_end == null or out_end.road == in_end.road:
		return null
	if out_end.position().distance_to(in_end.position()) > JOIN_TOLERANCE:
		return null
	var corner: RoadCorner = RoadCorner.between(out_end, in_end)
	if corner == null:
		return null
	# Each road is cut back by its own trim: equal at a rounded corner, per end at a crossing.
	var out_trim: float = corner.trim_at(out_end)
	var in_trim: float = corner.trim_at(in_end)
	if absf(float(leaving.to) - float(leaving.from)) <= out_trim or absf(float(entering.to) - float(entering.from)) <= in_trim:
		return null
	leaving.to = float(leaving.to) - out_trim if float(leaving.to) > float(leaving.from) else float(leaving.to) + out_trim
	entering.from = float(entering.from) + in_trim if float(entering.to) > float(entering.from) else float(entering.from) - in_trim
	return corner

## The road end a segment starts at (`at_start`) or runs out at, or null when that offset is not at
## either end of its road, or the path is no road view. Offsets within 1 cm of an end count.
static func _end_of(segment: Dictionary, at_start: bool) -> RoadEnd:
	var view: RoadWay3D = (segment.path as Path3D).get_parent() as RoadWay3D
	if view == null or view.road == null:
		return null
	var offset: float = float(segment.from) if at_start else float(segment.to)
	var length: float = view.road.ensure_curve().get_baked_length()
	if absf(offset) <= 0.01:
		return RoadEnd.of(view.road, false)
	if absf(offset - length) <= 0.01:
		return RoadEnd.of(view.road, true)
	return null

func _trim_end(source: Curve3D, distance: float) -> Curve3D:
	var result := Curve3D.new()
	var length: float = source.get_baked_length() - distance
	var offset: float = 0.0
	while offset < length:
		result.add_point(source.sample_baked(offset))
		offset += SAMPLE_SPACING
	result.add_point(source.sample_baked(length))
	return result

## Validate into a temporary curve, committing only after every join succeeds.
func assign(paths: Array[Path3D], backwards: bool = false) -> bool:
	if paths.is_empty():
		return false
	var candidate := Curve3D.new()
	candidate.bake_interval = 0.25
	var last: Vector3
	for index: int in range(paths.size()):
		var path: Path3D = paths[index]
		if not _is_usable_path(path):
			return false
		var length: float = path.curve.get_baked_length()
		var start: Vector3 = path.to_global(path.curve.sample_baked(0.0))
		var end: Vector3 = path.to_global(path.curve.sample_baked(length))
		var reverse: bool = backwards if index == 0 else last.distance_to(end) < last.distance_to(start)
		if index > 0 and last.distance_to(end if reverse else start) > JOIN_TOLERANCE:
			return false
		_append_path_samples(candidate, path, reverse, index > 0)
		last = candidate.get_point_position(candidate.point_count - 1)
	curve = candidate
	_paths.assign(paths)
	progress = 0.0
	return true

func _is_usable_path(path: Path3D) -> bool:
	return is_instance_valid(path) and path.is_inside_tree() \
		and path.curve != null and path.curve.get_baked_length() >= 0.01

## Include parent scale in sample density so offsets on the resulting curve
## measure world metres. Skip the shared endpoint when appending a further road.
func _append_path_samples(candidate: Curve3D, path: Path3D, reverse: bool, skip_start: bool) -> void:
	var length: float = path.curve.get_baked_length()
	var scale: Vector3 = path.global_basis.get_scale().abs()
	var count: int = maxi(1, ceili(length * maxf(scale.x, maxf(scale.y, scale.z)) / SAMPLE_SPACING))
	for sample: int in range(1 if skip_start else 0, count + 1):
		var offset: float = length * float(sample) / float(count)
		candidate.add_point(path.to_global(path.curve.sample_baked(length - offset if reverse else offset)))

#region Ground probe
## The physics space the route's roads are in, for the lane ground probe; null outside the tree.
static func _space_of(paths: Array[Path3D]) -> PhysicsDirectSpaceState3D:
	if paths.is_empty() or not is_instance_valid(paths[0]) or not paths[0].is_inside_tree():
		return null
	var world: World3D = paths[0].get_world_3d()
	return world.direct_space_state if world != null else null

## The shift to use at `point` (on the centre line): `shift` when there is road under the shifted
## point, else half of it, else 0 (the centre), with a warning once per place. When there is no road
## under the centre line either, there is nothing to compare with (collision not built yet, or a
## path that is no road) and `shift` is kept: the probe only ever pulls a lane in, never invents one.
static func _probe_lane(space: PhysicsDirectSpaceState3D, point: Vector3, right: Vector3, shift: float) -> float:
	if not is_road_under(space, point):
		return shift
	if is_road_under(space, point + right * shift):
		return shift
	var place := Vector3i(point.round())
	if not _warned_places.has(place):
		_warned_places[place] = true
		push_warning("RoadVehicleRoute: no road under the lane at %s, keeping closer to the centre" % point)
	return shift * 0.5 if is_road_under(space, point + right * shift * 0.5) else 0.0

## Whether there is a road surface at `point`, a point on a road's curve: see road_surface_at().
static func is_road_under(space: PhysicsDirectSpaceState3D, point: Vector3) -> bool:
	return not is_nan(road_surface_at(space, point))

## Height (world y) of the road surface that a downward ray through `point` (a point on a road's curve)
## finds within ROAD_SURFACE_BAND of it, or NAN: a road, a rounded corner piece or a crossing patch (a
## collider below a RoadWay3D, RoadCorner3D or RoadCrossing3D). Other things the ray meets first are
## looked past (tram rails set into the road, a tram standing there, a bridge overhead), up to
## PROBE_HITS of them. Terrain beside the road, another road far below an embankment, or nothing count
## as no road.
static func road_surface_at(space: PhysicsDirectSpaceState3D, point: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * PROBE_REACH, point - Vector3.UP * PROBE_REACH, CollisionLayers.WORLD)
	var skipped: Array[RID] = []
	for attempt: int in PROBE_HITS:
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty():
			return NAN
		var height: float = (hit.position as Vector3).y
		if absf(height - point.y) <= ROAD_SURFACE_BAND and is_road_view(hit.get("collider") as Node):
			return height
		skipped.append(hit.rid)
		query.exclude = skipped
	return NAN

## True for a node inside a road view: a road, a rounded corner piece or a crossing patch.
static func is_road_view(node: Node) -> bool:
	while node != null:
		if node is RoadWay3D or node is RoadCorner3D or node is RoadCrossing3D:
			return true
		node = node.get_parent()
	return false
#endregion

## Freed or detached infrastructure cannot supply a live driving path.
func is_valid() -> bool:
	if curve == null:
		return false
	for path: Path3D in _paths:
		if not is_instance_valid(path) or not path.is_inside_tree():
			return false
	return true

## Search near the saved progress, so intersecting routes cannot skip to a later segment.
func update_progress(world_position: Vector3, search_distance: float = 15.0) -> void:
	if not is_valid():
		return
	var first: float = maxf(0.0, progress - search_distance)
	var last: float = minf(curve.get_baked_length(), progress + search_distance)
	var closest: float = progress
	var best: float = INF
	var offset: float = first
	while offset <= last:
		var distance: float = world_position.distance_squared_to(curve.sample_baked(offset))
		if distance < best:
			best = distance
			closest = offset
		offset += 0.25
	progress = closest

func remaining() -> float:
	return maxf(0.0, curve.get_baked_length() - progress) if is_valid() else 0.0

func sample_ahead(distance: float) -> Vector3:
	return curve.sample_baked(minf(progress + distance, curve.get_baked_length()))

## Estimate curvature from nearby horizontal chords. Work backwards from
## each bend's speed so the car can brake while still on the straight.
func speed_before_bends(cruise_speed: float, deceleration: float, lateral_acceleration: float) -> float:
	var speed_squared: float = cruise_speed * cruise_speed
	# A bend farther away than the stopping distance cannot lower the cruise cap.
	var approach: float = speed_squared / (2.0 * deceleration)
	var last: float = minf(progress + approach + BEND_SAMPLE_SPACING, curve.get_baked_length())
	var offset: float = progress
	while offset < last:
		var curvature: float = _horizontal_curvature(offset)
		if curvature > 0.001:
			# Lateral acceleration is v² × curvature. Solve for the bend's speed
			# squared, with a low-speed floor so the car keeps moving through it.
			var corner_speed_squared: float = maxf(MIN_CORNER_SPEED * MIN_CORNER_SPEED, lateral_acceleration / curvature)
			# Give the brakes a little lead before the sampled bend.
			var distance: float = maxf(0.0, offset - progress - BEND_SAMPLE_SPACING)
			# Braking over distance d removes 2ad from v². Add that back to the
			# corner's v² to find how fast we can be going now and still slow in time.
			# The tightest approach limit wins, even if its bend is farther away.
			speed_squared = minf(speed_squared, corner_speed_squared + 2.0 * deceleration * distance)
		offset += BEND_SAMPLE_SPACING
	# Compare speeds in squared units to avoid a root for every sample. The
	# driver needs metres per second, so convert the winning limit just once.
	return sqrt(speed_squared)

## Estimate the bend at a distance along the baked route, in radians per metre.
## Compare the incoming and outgoing chords projected onto the XZ plane, so
## hills do not count as turns. A straight gives zero. A tighter turn gives a
## larger value, which lowers the safe corner speed.
func _horizontal_curvature(offset: float) -> float:
	var before: float = maxf(0.0, offset - BEND_SAMPLE_SPACING)
	var after: float = minf(curve.get_baked_length(), offset + BEND_SAMPLE_SPACING)
	var point: Vector3 = curve.sample_baked(offset)
	var incoming: Vector3 = point - curve.sample_baked(before)
	var outgoing: Vector3 = curve.sample_baked(after) - point
	var incoming_flat := Vector2(incoming.x, incoming.z)
	var outgoing_flat := Vector2(outgoing.x, outgoing.z)
	if incoming_flat.length_squared() < 0.01 or outgoing_flat.length_squared() < 0.01:
		return 0.0
	return absf(incoming_flat.angle_to(outgoing_flat)) / ((after - before) * 0.5)
