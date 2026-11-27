## One place where tram track ends meet: a line end, a joint of two roads, or a fork. Found by
## TramTrackNetwork.find_meetings(); its kind decides how the running tracks there are connected.
## Runtime data only, rebuilt with the network and never saved.
class_name TramMeeting extends RefCounted

enum Kind {
	## A single end with nothing else near: trams turn round here (U-turn).
	LINE_END,
	## Exactly two road ends: the running tracks continue into each other.
	JOINT,
	## Three or more road ends, or a road ending at another road's middle: needs switches (step 4d).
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

func kind() -> Kind:
	if not self.through.is_empty() or self.ends.size() > 2:
		return Kind.FORK
	return Kind.LINE_END if self.ends.size() == 1 else Kind.JOINT
