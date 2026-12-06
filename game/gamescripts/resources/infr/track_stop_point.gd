## A place on a track together with the direction a vehicle travels there: where a tram (or later a
## train) on automatic driving should stand, or where it stands now.
##
## The direction matters: on double tram track each running track is driven one way only, and a route
## to a point must arrive travelling the right way. `offset` is metres along the track's curve from its
## first node, whatever the direction.
##
## Domain-neutral: it holds the RailTrackData itself, so a tram network track and a railway track with
## the same number are never confused.
class_name TrackStopPoint extends RefCounted

var track: RailTrackData
## Metres along the track's curve, from its first node.
var offset: float = 0.0
## Direction of travel through the track's node order.
var direction: Enums.PathDirection = Enums.PathDirection.TRACK_NODES_INCREASE

static func of(on_track: RailTrackData, at_offset: float, travel: Enums.PathDirection) -> TrackStopPoint:
	var point := TrackStopPoint.new()
	point.track = on_track
	point.offset = at_offset
	point.direction = travel
	return point

## The same place, travelling the other way.
func reversed() -> TrackStopPoint:
	var other: Enums.PathDirection = Enums.PathDirection.TRACK_NODES_DECREASE \
		if self.direction == Enums.PathDirection.TRACK_NODES_INCREASE else Enums.PathDirection.TRACK_NODES_INCREASE
	return TrackStopPoint.of(self.track, self.offset, other)

## The point's vertex in RailNetworkGraph: its track, travelled in its direction.
func vertex_id() -> int:
	return RailNetworkGraph.vertex_id(self.track.num, self.direction)

## Metres from the point to where its track is left, travelling in its direction.
func remaining_on_track() -> float:
	var length: float = self.track.curve.get_baked_length()
	return length - self.offset if self.direction == Enums.PathDirection.TRACK_NODES_INCREASE else self.offset

## Metres from where its track is entered, travelling in its direction, to the point.
func into_track() -> float:
	return self.track.curve.get_baked_length() - self.remaining_on_track()

## Whether `other` lies on the same track in the same direction, at or ahead of this point.
func is_ahead_on_track(other: TrackStopPoint) -> bool:
	if other.track != self.track or other.direction != self.direction:
		return false
	return other.offset >= self.offset if self.direction == Enums.PathDirection.TRACK_NODES_INCREASE else other.offset <= self.offset

func world_position() -> Vector3:
	return self.track.curve.sample_baked(self.offset, true)

func _to_string() -> String:
	return "%s @ %.1f m %s" % [self.track.line_name, self.offset,
		"increasing" if self.direction == Enums.PathDirection.TRACK_NODES_INCREASE else "decreasing"]
