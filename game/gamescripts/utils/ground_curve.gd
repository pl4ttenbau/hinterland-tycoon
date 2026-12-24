## Lays a curve onto the ground. For line decoration (fences, walls): their author only chooses where the
## line runs, and the heights in between come from the terrain.
##
## Plain functions on curves, without a node or a map, so the game, the editor and tests share them.
class_name GroundCurve extends RefCounted

## Largest distance between two height samples, in metres. Close enough to follow the bumps of a meadow,
## while a fence of 100 m still needs only about 100 points.
const DEFAULT_STEP: float = 1.0

## A new curve with the same horizontal course as `source`, but standing on the ground. `source` stays as
## it is, so it can be laid down again after the terrain or its points changed.
##
## Lowering only the authored points would not be enough: between two points 25 m apart the line would
## still cut through hills and hang over dips. So every section is split into pieces of at most `step`
## metres, each with its own height. The authored points themselves are always kept.
##
## `height_at` takes a position and returns the ground height there, e.g. WorldMapScene.get_height_at.
## Both work in the curve's own coordinates. Where there is no ground (NaN: outside the terrain or over a
## hole) the authored height is kept.
static func follow(source: Curve3D, height_at: Callable, step: float = DEFAULT_STEP) -> Curve3D:
	var result := Curve3D.new()
	if source == null or source.point_count == 0:
		return result
	result.bake_interval = source.bake_interval
	for section: int in range(source.point_count - 1):
		var pieces: int = maxi(1, ceili(_flat_length(source, section) / step))
		# The section's last point is the next section's first one; adding it here would double it.
		for piece: int in range(pieces):
			_add_on_ground(result, _sample(source, section, float(piece) / pieces), height_at)
	_add_on_ground(result, source.get_point_position(source.point_count - 1), height_at)
	return result

static func _add_on_ground(result: Curve3D, point: Vector3, height_at: Callable) -> void:
	var ground: float = height_at.call(point)
	if is_finite(ground):
		point.y = ground
	result.add_point(point)

## Position within a section, `weight` running from 0 to 1.
static func _sample(source: Curve3D, section: int, weight: float) -> Vector3:
	# Without handles Curve3D.sample() moves slowly near the points and fast in between. The line is
	# straight anyway, so plain interpolation gives evenly spaced samples.
	if _is_straight(source, section):
		return source.get_point_position(section).lerp(source.get_point_position(section + 1), weight)
	return source.sample(section, weight)

static func _is_straight(source: Curve3D, section: int) -> bool:
	return source.get_point_out(section).is_zero_approx() and source.get_point_in(section + 1).is_zero_approx()

## Upper limit for a section's length seen from above: the way along its handles. A Bezier curve is never
## longer than that, so this at worst takes a few samples more than needed.
static func _flat_length(source: Curve3D, section: int) -> float:
	var from: Vector3 = source.get_point_position(section)
	var to: Vector3 = source.get_point_position(section + 1)
	var leaving: Vector3 = from + source.get_point_out(section)
	var arriving: Vector3 = to + source.get_point_in(section + 1)
	return _flat_distance(from, leaving) + _flat_distance(leaving, arriving) + _flat_distance(arriving, to)

static func _flat_distance(from: Vector3, to: Vector3) -> float:
	return Vector2(from.x, from.z).distance_to(Vector2(to.x, to.z))
