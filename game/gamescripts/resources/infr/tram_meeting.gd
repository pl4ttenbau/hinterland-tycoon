## One place where tram track ends meet: a line end, a joint of two roads, or a fork. Found by
## TramTrackNetwork.find_meetings(); its kind decides how the running tracks there are connected.
## Runtime data only, rebuilt with the network and never saved.
class_name TramMeeting extends RefCounted

enum Kind {
	## A single end with nothing else near: trams turn round here (U-turn).
	LINE_END,
	## Exactly two road ends: the running tracks continue into each other.
	JOINT,
	## Three or more road ends, or a road ending at another road's middle: needs switches. Only the
	## T (see t_parts()) is connected so far; other forks stay open and trams stop there.
	FORK,
}

## Where the first end arrived; every other end of this meeting lies within JOIN_DISTANCE of it.
var position: Vector3
## The tram track ends that meet here.
var ends: Array[TramTrackEnd] = []
## Tram tracks with a middle node here, so a road can end at another road's side (T-junction).
var through: Array[TramTrackData] = []

static func at(pos: Vector3) -> TramMeeting:
	var meeting := TramMeeting.new()
	meeting.position = pos
	return meeting

func add_end(tram: TramTrackData, at_last: bool) -> void:
	self.ends.append(TramTrackEnd.of(tram, at_last))

func has_end(tram_track_num: int, at_last: bool) -> bool:
	for end: TramTrackEnd in self.ends:
		if end.is_end_of(tram_track_num, at_last):
			return true
	return false

## Whether any end of this tram track is part of the meeting.
func has_track(tram_track_num: int) -> bool:
	for end: TramTrackEnd in self.ends:
		if end.tram.num == tram_track_num:
			return true
	return false

## The parts of a T fork: exactly three road ends and no road passing through.
##
## Naming, at the level of roads: the **main road** is the two road ends trams go straight on between;
## the **side road** is the third one, which trams turn into and out of. These words describe roads
## only. A single switch has its own words, **static** and **movable** arms (see
## TramTrackNetwork._switch()), and the two levels do not map onto each other: a T has six switches,
## and the side road holds the static arm of one and movable arms of others. That is why the side road
## is not called a "branch" or "movable" anything.
##
## Which road is the side road: the one marked TramTrackData.fork_side ("forkSide" in the JSON), if
## exactly one of the three is marked. Otherwise the geometry decides: the two ends whose roads leave
## the meeting most nearly in opposite directions are the main road.
## Returns {"main": [TramTrackEnd, TramTrackEnd], "side": TramTrackEnd}, or {} if this is no T.
func t_parts() -> Dictionary:
	if self.ends.size() != 3 or not self.through.is_empty():
		return {}
	var marked: Array[int] = []
	for index: int in 3:
		if self.ends[index].tram.fork_side:
			marked.append(index)
	if marked.size() == 1:
		return self._t_parts_with_side(marked[0])
	if marked.size() > 1:
		push_warning("Tram fork at %s: %d of its roads are marked forkSide; using the geometry" % [self.position, marked.size()])
	var away: Array[Vector3] = []
	for end: TramTrackEnd in self.ends:
		away.append(end.away())
	# The straightest pair is the one whose directions away from the meeting are most opposite.
	var side_index: int = 0
	var straightest: float = INF
	for index: int in 3:
		var pair_dot: float = away[(index + 1) % 3].dot(away[(index + 2) % 3])
		if pair_dot < straightest:
			straightest = pair_dot
			side_index = index
	return self._t_parts_with_side(side_index)

## The parts with the end at `side_index` as the side road and the other two as the main road.
func _t_parts_with_side(side_index: int) -> Dictionary:
	return {"main": [self.ends[(side_index + 1) % 3], self.ends[(side_index + 2) % 3]], "side": self.ends[side_index]}

## How sharply a JOINT turns, in radians: 0 where the two roads continue straight into each other,
## PI/2 at a right-angle corner. 0 for other kinds. Measured from the roads' directions away from the
## meeting (TramTrackEnd.away()), which are opposite on a straight joint.
func bend() -> float:
	if self.kind() != Kind.JOINT:
		return 0.0
	return PI - self.ends[0].away().angle_to(self.ends[1].away())

func kind() -> Kind:
	if not self.through.is_empty() or self.ends.size() > 2:
		return Kind.FORK
	return Kind.LINE_END if self.ends.size() == 1 else Kind.JOINT
