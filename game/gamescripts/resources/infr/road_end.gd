## One end of a road: the road and whether it is its last node (else its first).
##
## RoadMeeting groups these where roads meet. The road counterpart of TramTrackEnd: a typed object
## instead of a {"road", "at_last"} dictionary, so the questions about an end live in one place.
class_name RoadEnd extends RefCounted

var road: RoadData
## true: the road's last node; false: its first node.
var at_last: bool

static func of(road_data: RoadData, last: bool) -> RoadEnd:
	var end := RoadEnd.new()
	end.road = road_data
	end.at_last = last
	return end

func is_end_of(road_num: int, last: bool) -> bool:
	return self.road.num == road_num and self.at_last == last

func node() -> RoadNode:
	return (self.road.last_node() if self.at_last else self.road.first_node()) as RoadNode

## Where the road ends: its first or last node.
func position() -> Vector3:
	return self.node().position

## Horizontal unit direction in which the road leaves this end, into the road. Measured over three
## metres, like TramTrackEnd.away(), so the road's own smoothing right at the end doesn't tip it.
func away() -> Vector3:
	return InfrUtils.direction_into(self.road.ensure_curve(), self.at_last, 3.0, true)

## Distance along the road's curve where its mesh stops at this end: the corner trim in from the end.
func stop_distance() -> float:
	var length: float = self.road.length()
	var trim: float = self.road.corner_trim(self.at_last)
	return clampf(length - trim if self.at_last else trim, 0.0, length)

## +1 when the road's texture position grows going out of the road through this end, -1 when it
## shrinks (RoadData.texture_reversed): out through the last node runs along the curve, out through
## the first against it.
func texture_rate() -> float:
	return (1.0 if self.at_last else -1.0) * (-1.0 if self.road.texture_reversed else 1.0)

func _to_string() -> String:
	return "RoadWay_%d %s" % [self.road.num, "end" if self.at_last else "start"]
