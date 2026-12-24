## Passengers who wanted to go from one town to another and did not make it, all for the same reason.
## UnservedTrips collects them; one of these is one row of a list.
##
## Counted per game day, so that old days can be dropped: a gap the player has closed must not stay in the list.
class_name UnservedTrip extends RefCounted

## Each asks for something else from the player.
enum Reason {
	NONE,
	WAITED, ## A line goes there, but they gave up waiting: it comes too rarely or is full.
	NO_LINE, ## They gave up waiting, and no line goes there at all.
	NO_STATION_FROM, ## No station near their home.
	NO_STATION_TO, ## No station near where they wanted to go.
	NO_STATION, ## Neither here nor there.
	STOP_FULL, ## No room left at the stop.
}

## Where they were: the town of their home, or of the station they gave up at (on a trip with changes that can be
## a station on the way: there the connection was missing).
var from: TownData
var to: TownData
var reason: Reason
## Game day → passengers.
var by_day: Dictionary[int, int] = {}


func _init(_from: TownData, _to: TownData, _reason: Reason) -> void:
	from = _from
	to = _to
	reason = _reason


## Passengers on all days still counted.
func amount() -> int:
	var total: int = 0
	for count: int in by_day.values():
		total += count
	return total


## Whether it starts or ends in `town`.
func touches(town: TownData) -> bool:
	return from == town or to == town
