class_name VehicleStartPos extends Resource

## Network of the start track. Only railway track is looked up by number (track_num); tram running
## tracks are passed in directly (of_track()).
@export var infr_domain: StringName = EnumInfrDomain.RAIL

@export var track_num: int:
	get(): return track_num
	set(value):
		track_num = value
		if infr_domain == EnumInfrDomain.RAIL:
			track_obj = RailTrackData.get_by_num(value)
		
@export var track_obj: RailTrackData

@export var node_index: int

@export var dir: Enums.PathDirection

static func of(_track_num: int, _node_index: int, _dir: Enums.PathDirection) -> VehicleStartPos:
	var inst = VehicleStartPos.new()
	inst.track_num = _track_num
	inst.node_index = _node_index
	inst.dir = _dir
	return inst

## Start on a given running track of any network, e.g. a tram running track.
static func of_track(track: RailTrackData, _node_index: int, _dir: Enums.PathDirection) -> VehicleStartPos:
	var inst := VehicleStartPos.new()
	inst.infr_domain = track.infr_domain
	inst.track_num = track.num
	inst.track_obj = track
	inst.node_index = _node_index
	inst.dir = _dir
	return inst
