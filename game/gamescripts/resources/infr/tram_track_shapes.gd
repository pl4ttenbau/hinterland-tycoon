## The shapes of tram running tracks, as plain points: no tracks, nodes or junctions are made here.
## TramTrackNetwork decides which pieces exist and how they connect; this class only says where their
## points lie. Kept apart so the geometry can be read, tuned and tested on its own.
class_name TramTrackShapes extends RefCounted

## Horizontal unit vector to the right of the curve's direction at `offset`. Measured over a metre,
## so a single odd curve point cannot flip it.
static func right_of(curve: Curve3D, offset: float) -> Vector3:
	var length: float = curve.get_baked_length()
	var ahead: Vector3 = curve.sample_baked(minf(offset + 0.5, length), true) - curve.sample_baked(maxf(offset - 0.5, 0.0), true)
	ahead.y = 0.0
	if ahead.is_zero_approx():
		return Vector3.RIGHT
	# Facing along `ahead` with +Y up, the right-hand side is ahead × up.
	return ahead.normalized().cross(Vector3.UP).normalized()

## Points of a U-turn at a line end, along the centreline of the endcap mesh: from `enter` straight on
## to the loop, a semicircle of `radius` around `centre`, and straight on to `leave`.
## `inward` points from the line end into the line (InfrUtils.direction_into()); the loop bulges the
## other way, towards the line end. `arc_steps` segments make the semicircle.
static func uturn(enter: Vector3, leave: Vector3, centre: Vector3, inward: Vector3, radius: float, arc_steps: int) -> Array[Vector3]:
	# Unit vector from the loop centre towards the side the U-turn starts on, square to `inward`.
	var across: Vector3 = enter - centre
	across = (across - inward * across.dot(inward)).normalized()
	# The arc goes from `across` round the far side of the centre (away from the line) to `-across`.
	var points: Array[Vector3] = [enter]
	for step: int in arc_steps + 1:
		var angle: float = PI * step / arc_steps
		points.append(centre + across * radius * cos(angle) - inward * radius * sin(angle))
	points.append(leave)
	return points

## Points of a smooth connection from `from` to `to`, one every `spacing` metres or closer: a cubic
## Bézier that leaves `from` along `from_out` and arrives at `to` against `to_out` (both point out of
## the tracks being connected), so a tram crosses no kink at either end. Handles of 0.4 × the chord
## make a quarter turn close to a circular arc and keep a straight piece straight. The first and last
## points are exactly `from` and `to`.
static func bridge(from: Vector3, from_out: Vector3, to: Vector3, to_out: Vector3, spacing: float) -> Array[Vector3]:
	var handle: float = from.distance_to(to) * 0.4
	var p1: Vector3 = from + from_out * handle
	var p2: Vector3 = to + to_out * handle
	var steps: int = maxi(2, ceili(from.distance_to(to) / spacing))
	var points: Array[Vector3] = []
	for step: int in steps + 1:
		points.append(from.bezier_interpolate(p1, p2, to, float(step) / steps))
	points[0] = from
	points[steps] = to
	return points

## Unit direction pointing out of a track at one of its end nodes, away from the track.
static func outward(node: RailNodeData) -> Vector3:
	var track: RailTrackData = node.parent_line
	var inner: RailNodeData = track.get_rail_node(1) if node.is_first() else track.get_rail_node(track.nodes.size() - 2)
	var out: Vector3 = node.position - inner.position
	return out.normalized() if not out.is_zero_approx() else Vector3.FORWARD
