## One place where roads meet: a corner or joint of two road ends, or a crossing of three or more.
##
## Why this exists: every road is drawn as its own strip (RoadWay3D), cut square at its first and
## last node. Where two strips meet at an angle, the square ends leave a wedge-shaped gap on the
## outside of the bend and overlap on the inside, where the two textures flicker and don't line up.
## Meetings are the input for fixing that: joints get matching end directions so the cut faces
## coincide, crossings get one patch mesh instead of overlapping strips.
##
## Found by find_all() from road positions alone, with the same tolerance that routing uses
## (RoadPathfinder.JOIN_TOLERANCE), so "drawn as joined" and "driven as joined" agree. Positions are
## compared in 3D: a road crossing over another on a bridge is not a meeting.
## Runtime data only, rebuilt from the roads and never saved. The road counterpart of TramMeeting.
class_name RoadMeeting extends RefCounted

enum Kind {
	## Exactly two road ends and no road passing through: an L corner, or a straight joint.
	JOINT,
	## Three or more road ends, or any road passing through (a T at another road's middle, or an X).
	CROSSING,
}

## Two nodes at most this far apart count as one meeting point.
const JOIN_TOLERANCE: float = RoadPathfinder.JOIN_TOLERANCE

## Where the first member arrived; every other member lies within JOIN_TOLERANCE of it.
var position: Vector3
## The road ends that meet here.
var ends: Array[RoadEnd] = []
## Middle nodes of roads passing through here (not ends): the main road of a T whose side road ends
## at it, or both roads of an X. Nodes, not roads, since the patch later needs where they pass.
var through: Array[RoadNode] = []

static func at(pos: Vector3) -> RoadMeeting:
	var meeting := RoadMeeting.new()
	meeting.position = pos
	return meeting

#region Finding
## All meetings of `roads`: groups of two or more road ends or passing roads at one point. A lone
## dead end is no meeting (nothing to join).
##
## Seeds are every road end and every middle node carrying a RoadCross (the editor's record that
## another road connects there; it lets an X of two passing roads be found without any end). Each
## seed joins the first meeting within JOIN_TOLERANCE, otherwise starts a new one. Afterwards each
## meeting picks up middle nodes of other roads lying on it, even without a cross: saved maps don't
## always record one on both sides (see RoadPathfinder._find_links()).
##
## The search compares each seed with every meeting found so far, like TramTrackNetwork.find_meetings().
## Fine for a few hundred roads per map; a spatial grid would be the next step if maps grow far beyond.
static func find_all(roads: Array[RoadData]) -> Array[RoadMeeting]:
	var found: Array[RoadMeeting] = []
	for road: RoadData in roads:
		if road.node_count() < 2:
			continue
		for at_last: bool in [false, true]:
			var end := RoadEnd.of(road, at_last)
			_meeting_near(found, end.position()).ends.append(end)
		for node: RoadNode in road.nodes:
			if node.cross != null and not node.is_first() and not node.is_last():
				_meeting_near(found, node.position).through.append(node)
	var meetings: Array[RoadMeeting] = []
	for meeting: RoadMeeting in found:
		meeting._add_passing_nodes(roads)
		if meeting.member_count() >= 2:
			meetings.append(meeting)
	return meetings

## The meeting within JOIN_TOLERANCE of `pos`, or a new one there (appended to `found`).
static func _meeting_near(found: Array[RoadMeeting], pos: Vector3) -> RoadMeeting:
	for candidate: RoadMeeting in found:
		if candidate.position.distance_to(pos) <= JOIN_TOLERANCE:
			return candidate
	var meeting := RoadMeeting.at(pos)
	found.append(meeting)
	return meeting

## Add middle nodes of roads passing through without a RoadCross. A road's own middle nodes near one
## of its ends don't count (a very short road would otherwise pass through its own corner).
func _add_passing_nodes(roads: Array[RoadData]) -> void:
	for road: RoadData in roads:
		if self.has_road_end(road.num) or not road.is_near(self.position, JOIN_TOLERANCE):
			continue
		for node: RoadNode in road.nodes:
			if node.is_first() or node.is_last() or self.through.has(node):
				continue
			if node.position.distance_to(self.position) <= JOIN_TOLERANCE:
				self.through.append(node)
#endregion

#region Questions
func member_count() -> int:
	return self.ends.size() + self.through.size()

func has_end(road_num: int, at_last: bool) -> bool:
	for end: RoadEnd in self.ends:
		if end.is_end_of(road_num, at_last):
			return true
	return false

## Whether either end of this road is part of the meeting.
func has_road_end(road_num: int) -> bool:
	for end: RoadEnd in self.ends:
		if end.road.num == road_num:
			return true
	return false

func kind() -> Kind:
	return Kind.JOINT if self.ends.size() == 2 and self.through.is_empty() else Kind.CROSSING

## How sharply a JOINT turns, in radians: 0 where the two roads continue straight into each other,
## PI/2 at a right-angle corner. 0 for crossings. Measured from the roads' directions away from the
## meeting (RoadEnd.away()), which are opposite on a straight joint. Same measure as TramMeeting.bend().
func bend() -> float:
	if self.kind() != Kind.JOINT:
		return 0.0
	return PI - self.ends[0].away().angle_to(self.ends[1].away())
#endregion

func _to_string() -> String:
	return "RoadMeeting(%s, %d ends, %d through)" % [self.position, self.ends.size(), self.through.size()]
