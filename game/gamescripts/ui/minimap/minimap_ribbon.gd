## One road or track as triangles for minimap_line.gdshader, which explains what the numbers mean. Each piece between two
## points is two triangles. They have no width here, the shader gives them one.
class_name MinimapRibbon extends RefCounted

## How finely a curve is followed: a new point wherever it has turned by this many degrees …
const TOLERANCE_DEGREES: float = 4.0
## … but at most 2 ^ this many pieces between two of its own points.
const MOST_HALVINGS: int = 4

## Corners of the triangles, three each: world x and z.
var corners: PackedVector2Array = []
## Metres along the line, and side and direction across.
var uvs: PackedVector2Array = []


static func of_curve(curve: Curve3D) -> MinimapRibbon:
	return of_points(flat(curve.tessellate(MOST_HALVINGS, TOLERANCE_DEGREES)))


## Points in the world as seen from above.
static func flat(points: PackedVector3Array) -> PackedVector2Array:
	var seen: PackedVector2Array = []
	for point: Vector3 in points:
		seen.append(Vector2(point.x, point.z))
	return seen


static func of_points(line: PackedVector2Array) -> MinimapRibbon:
	var ribbon := MinimapRibbon.new()
	# Two points on the same spot have no direction between them.
	var points: PackedVector2Array = []
	for point: Vector2 in line:
		if points.is_empty() or not point.is_equal_approx(points[-1]):
			points.append(point)
	if points.size() < 2:
		return ribbon
	var across: float = _angle_across(points, 0)
	var along: float = 0.0
	for index: int in points.size() - 1:
		var next_across: float = _angle_across(points, index + 1)
		var next_along: float = along + points[index].distance_to(points[index + 1])
		ribbon._add_piece(points[index], points[index + 1], Vector2(along, across), Vector2(next_along, next_across))
		across = next_across
		along = next_along
	return ribbon


## 1 + the angle of the direction across the line at a point. In a bend that is the middle between the pieces before and
## after it, so they meet without a gap.
static func _angle_across(points: PackedVector2Array, index: int) -> float:
	var before: Vector2 = points[index] - points[maxi(index - 1, 0)]
	var after: Vector2 = points[mini(index + 1, points.size() - 1)] - points[index]
	var way: Vector2 = before.normalized() + after.normalized()
	# Straight back again: any side will do.
	if way.is_zero_approx():
		way = after
	return 1.0 + fposmod(way.orthogonal().angle(), TAU)


func _add_piece(from: Vector2, to: Vector2, uv_from: Vector2, uv_to: Vector2) -> void:
	var other_from := Vector2(uv_from.x, -uv_from.y)
	var other_to := Vector2(uv_to.x, -uv_to.y)
	corners.append_array([from, from, to, from, to, to])
	uvs.append_array([uv_from, other_from, uv_to, other_from, other_to, uv_to])
