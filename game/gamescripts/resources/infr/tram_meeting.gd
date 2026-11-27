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
## The tram track ends that meet here: {"tram": TramTrackData, "at_last": bool}.
var ends: Array[Dictionary] = []
## Tram tracks with a middle node here, so a road can end at another road's side (T-junction).
var through: Array[TramTrackData] = []

static func at(pos: Vector3) -> TramMeeting:
	var meeting := TramMeeting.new()
	meeting.position = pos
	return meeting

func add_end(tram: TramTrackData, at_last: bool) -> void:
	self.ends.append({"tram": tram, "at_last": at_last})

func has_end(tram_track_num: int, at_last: bool) -> bool:
	for end: Dictionary in self.ends:
		if end.tram.num == tram_track_num and end.at_last == at_last:
			return true
	return false

## Whether any end of this tram track is part of the meeting.
func has_track(tram_track_num: int) -> bool:
	for end: Dictionary in self.ends:
		if end.tram.num == tram_track_num:
			return true
	return false

## The parts of a T fork: exactly three road ends and no road passing through. The two ends whose
## roads leave the meeting most nearly in opposite directions form the main road, trams go straight
## on between them; the third road is the stem, which trams turn into and out of.
## Returns {"main": [end, end], "stem": end} (ends as in `ends`), or {} if this is no T.
func t_parts() -> Dictionary:
	if self.ends.size() != 3 or not self.through.is_empty():
		return {}
	var away: Array[Vector3] = []
	for end: Dictionary in self.ends:
		away.append(TramMeeting.away_from_end(end.tram, end.at_last))
	# The straightest pair is the one whose directions away from the meeting are most opposite.
	var stem_index: int = 0
	var straightest: float = INF
	for index: int in 3:
		var pair_dot: float = away[(index + 1) % 3].dot(away[(index + 2) % 3])
		if pair_dot < straightest:
			straightest = pair_dot
			stem_index = index
	return {"main": [self.ends[(stem_index + 1) % 3], self.ends[(stem_index + 2) % 3]], "stem": self.ends[stem_index]}

## Horizontal unit direction in which a road leaves one of its ends, into the road. Measured over a
## few metres, so the road's own smoothing right at the end doesn't tip it.
static func away_from_end(tram: TramTrackData, at_last: bool) -> Vector3:
	var curve: Curve3D = tram.ensure_curve()
	var length: float = curve.get_baked_length()
	var at: float = length if at_last else 0.0
	var inside: float = clampf(at + (-3.0 if at_last else 3.0), 0.0, length)
	var away: Vector3 = curve.sample_baked(inside, true) - curve.sample_baked(at, true)
	away.y = 0.0
	return away.normalized() if not away.is_zero_approx() else Vector3.FORWARD

func kind() -> Kind:
	if not self.through.is_empty() or self.ends.size() > 2:
		return Kind.FORK
	return Kind.LINE_END if self.ends.size() == 1 else Kind.JOINT
