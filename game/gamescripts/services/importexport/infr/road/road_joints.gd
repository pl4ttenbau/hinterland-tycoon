## Makes roads that meet at a gentle joint leave the shared node along one line, so their meshes join
## without a seam.
##
## The problem: every road is its own mesh strip (RoadWay3D), cut square at its ends, square to the
## curve's direction there. When two roads at a joint end in slightly different directions, the two
## cut faces are tilted against each other: a wedge-shaped gap opens on the outside of the bend and
## the strips overlap on the inside, where the textures flicker and don't line up.
##
## The fix here: give both ends one shared direction, halfway between the two (RoadData.start_heading/
## end_heading become end handles of the curves). Then both cut faces lie on the same cross-section
## and the strips meet exactly. Only gentle joints get this (up to MAX_BEND): there the shared
## direction differs little from each road's own, so the roads barely change shape. Sharper corners
## need the end rounded over a longer stretch (a later step); crossings of three or more roads need a
## patch mesh (also later).
##
## Pure data: works on RoadData only, no views. Views follow by themselves, since RoadWay3D redraws
## on RoadData.curve_built.
class_name RoadJoints extends RefCounted

## Joints bending up to this much get a shared end direction.
const MAX_BEND: float = deg_to_rad(30.0)

## Set the end headings of `roads` from their joints and rebuild the curves that changed. Clears
## headings first, so it can run again after the network changed (a road split, erased or added)
## without old joints sticking. Returns how many joints were aligned.
static func align(roads: Array[RoadData]) -> int:
	# Measure the roads' own directions, not ones a previous run imposed.
	var changed: Dictionary = {}
	for road: RoadData in roads:
		if road.has_headings():
			road.start_heading = Vector3.ZERO
			road.end_heading = Vector3.ZERO
			road.build_curve()
			changed[road] = true
	var aligned: int = 0
	for meeting: RoadMeeting in RoadMeeting.find_all(roads):
		if meeting.kind() != RoadMeeting.Kind.JOINT or meeting.bend() > MAX_BEND:
			continue
		var first: RoadEnd = meeting.ends[0]
		var second: RoadEnd = meeting.ends[1]
		# The direction of travel from the first road into the second. On a joint the two roads
		# leave the node in nearly opposite directions; their difference is the line through both.
		var through: Vector3 = (second.away() - first.away()).normalized()
		if through.is_zero_approx():
			continue
		_set_heading(first, -through)
		_set_heading(second, through)
		changed[first.road] = true
		changed[second.road] = true
		aligned += 1
	for road: RoadData in changed:
		road.build_curve()
	return aligned

static func _set_heading(end: RoadEnd, heading: Vector3) -> void:
	if end.at_last:
		end.road.end_heading = heading
	else:
		end.road.start_heading = heading
