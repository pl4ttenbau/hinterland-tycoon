@tool
## World-space road geometry prepared once for residence access searches in editor or game.
class_name RoadCurveCandidate extends RefCounted

var num: int
var curve: Curve3D
## Box around the points and their handles. A curve never leaves it, so a road can be ruled out by its box.
var bounds: AABB

func _init(road_num: int, world_curve: Curve3D) -> void:
	num = road_num
	curve = world_curve
	if curve == null or curve.point_count == 0:
		return
	bounds = AABB(curve.get_point_position(0), Vector3.ZERO)
	for index: int in range(curve.point_count):
		var point: Vector3 = curve.get_point_position(index)
		bounds = bounds.expand(point).expand(point + curve.get_point_in(index)).expand(point + curve.get_point_out(index))

## False if the road is certainly further away than `distance`. Unlike is_valid() and every exact search, this
## does not bake the curve, which is what costs time on a map with hundreds of roads.
func may_reach(position: Vector3, distance: float) -> bool:
	# One metre extra, so that rounding never rules out a road right at the limit.
	return curve != null and bounds.grow(distance + 1.0).has_point(position)

func is_valid() -> bool:
	return num >= 0 and curve != null and curve.point_count >= 2 and curve.get_baked_length() > 0.0

static func from_curve(road_num: int, local_curve: Curve3D, transform: Transform3D) -> RoadCurveCandidate:
	var world_curve := Curve3D.new()
	if local_curve != null:
		for index: int in range(local_curve.point_count):
			world_curve.add_point(transform * local_curve.get_point_position(index),
				transform.basis * local_curve.get_point_in(index), transform.basis * local_curve.get_point_out(index))
	return RoadCurveCandidate.new(road_num, world_curve)
