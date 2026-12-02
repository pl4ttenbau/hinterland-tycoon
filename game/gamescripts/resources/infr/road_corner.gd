## A sharp corner where two road ends meet, rounded on the inside.
##
## At a corner sharper than RoadJoints.MAX_BEND the two roads can't just share an end direction: the
## corner node stays put, so each road would swing out about 2 m before it (see RoadJoints). Instead
## both roads stop `trim` metres short of the node (RoadData.start_corner_trim/end_corner_trim) and a
## rounded line bridges the gap, leaving each road along its own direction there. The mesh ends
## then line up exactly with the rounded piece at both ends, and the corner is cut on the inside like
## a real street corner.
##
## The rounded line is what RoadCorner3D draws and what road vehicles drive (RoadVehicleRoute): drawn
## and driven agree. The roads' own curves stay whole, so routing, stops and offsets don't change.
## Same shape and clearance as the tram corners (TramTrackNetwork.corner_clearance(), and
## TramTrackShapes.bridge() for the line), so tram rails at a corner lie on the rounded road.
##
## Runtime data only, rebuilt from the roads and never saved.
class_name RoadCorner extends RefCounted

## Spacing of the rounded line's points, in metres. The road tiles have a slice every 1.5-1.8 m.
const POINT_SPACING: float = 1.0
## How far apart the samples are that measure a road's direction where it stops, in metres.
const TANGENT_SPAN: float = 0.25

## The two road ends of the corner, in the order the corner was found.
var first: RoadEnd
var second: RoadEnd
## How far before the corner node the roads stop, in metres: the same for both at a rounded corner.
## Between two ends of a crossing (see between()) each stops at its own trim; trim_at() is exact.
var trim: float

static func of(a: RoadEnd, b: RoadEnd, clearance: float) -> RoadCorner:
	var corner := RoadCorner.new()
	corner.first = a
	corner.second = b
	corner.trim = clearance
	return corner

## The rounded line between two ends that meet, as set up by RoadJoints: null unless both ends stop
## short. Used by the route builder, which finds the two ends from consecutive road segments. Besides
## rounded corners that includes turning between two ends of a crossing, whose ends also stop short
## (RoadCrossing): the vehicle then drives a rounded line across the patch.
static func between(a: RoadEnd, b: RoadEnd) -> RoadCorner:
	var a_trim: float = a.road.corner_trim(a.at_last)
	if a_trim <= 0.0 or b.road.corner_trim(b.at_last) <= 0.0:
		return null
	return RoadCorner.of(a, b, a_trim)

#region Clearance
## How far both roads stop short of a corner bending `bend` radians: where a circle of
## TramTrackNetwork.CORNER_RADIUS touches both centrelines, radius × tan(bend / 2). Capped like the
## tram corners at CORNER_MAX_CLEARANCE and at CORNER_ROAD_SHARE of the shorter road, so a short road
## keeps most of its length. Shared with the trams on purpose: their corner rails then fit the road.
static func clearance(bend: float, shorter_road_length: float) -> float:
	var full: float = TramTrackNetwork.CORNER_RADIUS * tan(bend / 2.0)
	return minf(full, minf(TramTrackNetwork.CORNER_MAX_CLEARANCE, shorter_road_length * TramTrackNetwork.CORNER_ROAD_SHARE))

## The radius of the rounded line for a corner bending `bend` with this clearance: the circle that
## touches both centrelines `trim` metres from the node. A capped clearance gives a tighter circle.
static func radius_for(bend: float, trim: float) -> float:
	var half_tan: float = tan(bend / 2.0)
	return trim / half_tan if half_tan > 0.0 else INF
#endregion

#region Geometry
## Where the road at `end` stops: `trim` metres before its end, on its curve.
func stop_point(end: RoadEnd) -> Vector3:
	var curve: Curve3D = end.road.ensure_curve()
	return curve.sample_baked(self._stop_offset(end), true)

## Unit direction at the stop point, along the road towards the corner node: the way the rounded
## line leaves this road.
func towards_corner(end: RoadEnd) -> Vector3:
	var curve: Curve3D = end.road.ensure_curve()
	var length: float = curve.get_baked_length()
	var at: float = self._stop_offset(end)
	var ahead: Vector3 = curve.sample_baked(clampf(at + TANGENT_SPAN, 0.0, length), true)
	var behind: Vector3 = curve.sample_baked(clampf(at - TANGENT_SPAN, 0.0, length), true)
	var along: Vector3 = (ahead - behind) if end.at_last else (behind - ahead)
	return along.normalized() if not along.is_zero_approx() else Vector3.FORWARD

## The rounded line from the first road's stop point to the second's, about POINT_SPACING apart.
## Each end leaves along its road's direction, so it continues the road without a kink.
func points() -> Array[Vector3]:
	return TramTrackShapes.bridge(self.stop_point(self.first), self.towards_corner(self.first),
		self.stop_point(self.second), self.towards_corner(self.second), POINT_SPACING)

## The rounded line as a curve, ordered from `from` (one of the two ends) to the other end.
func curve_from(from: RoadEnd) -> Curve3D:
	var line: Array[Vector3] = self.points()
	if from != self.first and not from.is_end_of(self.first.road.num, self.first.at_last):
		line.reverse()
	var built := Curve3D.new()
	for pos: Vector3 in line:
		built.add_point(pos)
	return built

## Where the texture starts on the rounded line, in metres, drawn from the first road's stop point
## (curve_from(first)): the first road's texture position there, so it carries on from that road
## (RoadJoints.chain_textures() places the second road to carry on from the corner).
func texture_offset() -> float:
	return self.first.road.texture_at(self.first.stop_distance())

## Whether the texture position shrinks along the rounded line (see texture_offset()).
func texture_reversed() -> bool:
	return self.first.texture_rate() < 0.0

## How far before the node the road at `end` stops: its own trim as stored on the road, which at
## a crossing differs per end, else this corner's trim.
func trim_at(end: RoadEnd) -> float:
	var own: float = end.road.corner_trim(end.at_last)
	return own if own > 0.0 else self.trim

## Distance along the road's curve where it stops at `end`.
func _stop_offset(end: RoadEnd) -> float:
	var length: float = end.road.ensure_curve().get_baked_length()
	var stop: float = self.trim_at(end)
	return clampf(length - stop if end.at_last else stop, 0.0, length)
#endregion

func _to_string() -> String:
	return "RoadCorner(%s / %s, trim %.1f m)" % [self.first, self.second, self.trim]
