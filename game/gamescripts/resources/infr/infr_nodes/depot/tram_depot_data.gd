@icon("res://assets/icons/icon_depot_white.png")
## A tram depot at one end of a tram track, where trams are bought. Copied from RoadDepotData.
##
## Saved in world/<map>/jsondata/vehicles_depots.json under "tramDepots":
## {"num", "tramTrackNum", "trackPos": "START" | "END", ["name"]}. Numbers are only unique among tram
## depots; rail and road depots count separately.
class_name TramDepotData extends GameEntityData

#region Properties
@export var depot_name: StringName

## The tram track (TramTrackData, one per road) the depot stands at.
@export var tram_track_num: int

## The end of that tram track the depot stands at: "START" (its first node) or "END" (its last).
@export var track_pos: String
#endregion

#region Constructor
func _init():
	super(EnumEntityType.TRAM_DEPOT)

static func of_json(_dict: Dictionary) -> TramDepotData:
	var inst := TramDepotData.new()
	inst.num = _dict.get("num")
	inst.tram_track_num = _dict.get("tramTrackNum")
	inst.track_pos = _dict.get("trackPos")
	if _dict.has("name"):
		inst.depot_name = _dict.get("name")
	return inst
#endregion

#region Getters
static func get_by_num(depot_num: int) -> TramDepotData:
	for depot: TramDepotData in GlobalState.tram_depots:
		if depot.num == depot_num:
			return depot
	Loggie.warn("Cannot find tram depot with num %d" % depot_num)
	return null

## The depot standing at one end of a tram track, or null. Only the depot knows its track (the track
## data has no link back), so this searches the loaded depots.
static func at_end(tram_track_num: int, at_last: bool) -> TramDepotData:
	for depot: TramDepotData in GlobalState.tram_depots:
		if depot.tram_track_num == tram_track_num and depot.has_valid_end() and depot.is_at_start() != at_last:
			return depot
	return null

func is_at_start() -> bool:
	return self.track_pos == "START"

func has_valid_end() -> bool:
	return self.track_pos in ["START", "END"]

## The running track a new tram leaves the depot on, and where on it, as a start position. Trams keep
## right, so they leave on the track that runs away from the depot: at the road's first node that is
## the right-hand track (driven in node order), at its last node the left-hand one (driven against
## it). Null when the depot's tram track has no running tracks.
func start_position(network: TramTrackNetwork) -> VehicleStartPos:
	if network == null or not self.has_valid_end():
		return null
	if self.is_at_start():
		var right: RailTrackData = network.right_track(self.tram_track_num)
		return VehicleStartPos.of_track(right, 0, Enums.PathDirection.TRACK_NODES_INCREASE) if right != null else null
	var left: RailTrackData = network.left_track(self.tram_track_num)
	return VehicleStartPos.of_track(left, left.node_count() - 1, Enums.PathDirection.TRACK_NODES_DECREASE) if left != null else null

func get_display_letter() -> String:
	var depot_name_str: String = self.depot_name
	if self.depot_name: return depot_name_str[0].to_upper()
	return "?"
#endregion
