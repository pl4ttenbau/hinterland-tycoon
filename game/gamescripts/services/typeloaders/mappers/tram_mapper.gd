@tool
## Tram track records of world/<map>/jsondata/tram_tracks.json <-> TramTrackData, both ways.
##
## A record: {"num", "roadNum", ["name"], ["tag"], ["forkSide"]} ("forkSide": true marks the side road
## of a T fork, see TramTrackData.fork_side). The geometry is the host road's; when
## tram track can cover part of a road, the range becomes extra optional fields here.
class_name TramMapper extends RefCounted

#region Reading
## The track for a record, or null (with the reason pushed as an error). Not laid on its road yet:
## the loader resolves roadNum and calls TramTrackData.follow().
static func tram_track_from_dict(data: Dictionary) -> TramTrackData:
	var problem: String = validation_error(data)
	if not problem.is_empty():
		push_error(problem)
		return null
	var track := TramTrackData.of(int(data["num"]), int(data["roadNum"]))
	track.line_name = data.get("name", "")
	track.tag = data.get("tag", "")
	track.fork_side = data.get("forkSide", false)
	return track
#endregion

#region Writing
## The record for a track, in file order; optional fields only when set.
static func tram_track_to_dict(track: TramTrackData) -> Dictionary:
	var record: Dictionary = {"num": track.num, "roadNum": track.road_num}
	if not track.line_name.is_empty():
		record["name"] = track.line_name
	if not track.tag.is_empty():
		record["tag"] = track.tag
	if track.fork_side:
		record["forkSide"] = true
	return record
#endregion

#region Validation
## Why `data` is not a valid tram track record, or "" when it is.
static func validation_error(data: Variant) -> String:
	if not data is Dictionary or not InterchangeData.is_valid_num(data.get("num")):
		return "Tram track requires a nonnegative integer num"
	var num: int = int(data["num"])
	if not InterchangeData.is_valid_num(data.get("roadNum")):
		return "Tram track %d requires a nonnegative integer roadNum" % num
	for field: String in ["name", "tag"]:
		if data.has(field) and not data[field] is String:
			return "Tram track %d %s must be a string" % [num, field]
	if data.has("forkSide") and not data["forkSide"] is bool:
		return "Tram track %d forkSide must be true or false" % num
	return ""
#endregion
