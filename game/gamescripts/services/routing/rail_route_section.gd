## One section of a railway train's route: from where the train stands to one route point (train routing
## step 3b, 2026-12-06). Which way the train sets off, which of the point's places it drives to, and
## the path there.
##
## A train may reverse in place before it sets off, at a stop or marker it stands at (user decision:
## trains simply reverse, no running round). Then its rear becomes its front, so the section starts at the
## rear, travelling the other way. The point may be reached in either direction of travel (rail stops
## and markers are passable both ways: RailStopPlaces.for_point()).
##
## Of all combinations the cheapest wins: path length plus RailNetworkGraph.REVERSAL_COST per reversal,
## both the one at the start and those at track ends on the way (RailRoutePath.reversals).
##
## Planning only: nothing is driven or switched here (that is step 4).
class_name RailRouteSection extends RefCounted

## Whether the train reverses before setting off; `start` is then its rear.
var reverse_first: bool = false
## Where the section begins: the train's front, or its rear when reverse_first, in the direction it sets off.
var start: TrackStopPoint
## The point's place the section ends at.
var target: TrackStopPoint
var path: RailRoutePath

## The cheapest section from a train to any of `places`, or null when none can be reached.
## `front`: the train's front, travelling the way it faces. `rear`: its rear, travelling the other way,
## or null when the train may not reverse before setting off.
static func plan(graph: RailNetworkGraph, front: TrackStopPoint, rear: TrackStopPoint, places: Array[TrackStopPoint]) -> RailRouteSection:
	var best: RailRouteSection = null
	for reversed: bool in [false, true]:
		var from: TrackStopPoint = rear if reversed else front
		if from == null:
			continue
		for place: TrackStopPoint in places:
			var found: RailRoutePath = RailRoutePath.find(graph, from, place)
			if found == null:
				continue
			var section := RailRouteSection.new()
			section.reverse_first = reversed
			section.start = from
			section.target = place
			section.path = found
			# Ties keep the earlier section: setting off forwards, then places in node order first.
			if best == null or section.cost() < best.cost():
				best = section
	return best

## How many times the train turns round on this section, the one before setting off included.
func reversal_count() -> int:
	return path.reversals.size() + (1 if reverse_first else 0)

## What the section costs when sections are compared: metres to drive plus REVERSAL_COST per reversal.
func cost() -> float:
	return path.length + reversal_count() * RailNetworkGraph.REVERSAL_COST

func _to_string() -> String:
	return "%s%s → %s, %.0f m, %d reversals" % ["reverse, " if reverse_first else "", start, target, path.length, reversal_count()]
