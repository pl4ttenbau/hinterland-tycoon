## Tells what became of a road that was cut in two, see RoadSplitter and RoadsLoader.road_splitted. Whoever keeps a place on a
## road (a stop, a marker, a depot) asks road_at() and distance_on() where that place is now.
class_name RoadSplit extends RefCounted

## The part from the old road's start to the cut. It is still the same RoadData, with its number.
var first: RoadData
## The part after the cut, a new road with a number of its own.
var second: RoadData
## Where the cut is, in metres along the old road.
var cut: float


static func of(first_part: RoadData, second_part: RoadData) -> RoadSplit:
	var split := RoadSplit.new()
	split.first = first_part
	split.second = second_part
	split.cut = first_part.length()
	return split


## Which part has the place that was `distance` metres along the old road.
func road_at(distance: float) -> RoadData:
	return first if distance <= cut else second


## How far along its part (road_at()) that place is now.
func distance_on(distance: float) -> float:
	return distance if distance <= cut else distance - cut
