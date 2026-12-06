## One end of a tram track: the track and whether it is its last node (else its first).
##
## Meetings group these, the network connects its running tracks by them. A typed object instead of
## a {"tram", "at_last"} dictionary, so the questions about an end live in one place.
class_name TramTrackEnd extends RefCounted

var tram: TramTrackData
## true: the track's last node; false: its first node.
var at_last: bool

static func of(track: TramTrackData, last: bool) -> TramTrackEnd:
	var end := TramTrackEnd.new()
	end.tram = track
	end.at_last = last
	return end

func is_end_of(tram_track_num: int, last: bool) -> bool:
	return self.tram.num == tram_track_num and self.at_last == last

## Where the track ends: its first or last node.
func position() -> Vector3:
	return (self.tram.last_node() if self.at_last else self.tram.first_node()).position

## Horizontal unit direction in which the road leaves this end, into the road. Measured over three
## metres, so the road's own smoothing right at the end doesn't tip it.
func away() -> Vector3:
	return InfrUtils.direction_into(self.tram.ensure_curve(), self.at_last, 3.0, true)

func _to_string() -> String:
	return "TramTrack_%d %s" % [self.tram.num, "end" if self.at_last else "start"]
