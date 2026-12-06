## Where a new train (or tram) is placed: a node of a running track and the direction it sets off in.
##
## Only the address is stored: network, track number, node index. The track itself is looked up when
## asked (track()), from the network's live store, so a start position never holds a stale track and
## setting a field never has hidden side effects.
class_name VehicleStartPos extends Resource

## Network of the start track: RAIL for railway track, TRAM for tram running tracks. Track numbers
## repeat across networks, so the number alone doesn't say which track is meant.
@export var infr_domain: StringName = EnumInfrDomain.RAIL

@export var track_num: int

## Index of the start node on that track.
@export var node_index: int

## Direction the vehicle sets off in, along the track's node order.
@export var dir: Enums.PathDirection

## Start on railway track number `_track_num`.
static func of(_track_num: int, _node_index: int, _dir: Enums.PathDirection) -> VehicleStartPos:
	var inst := VehicleStartPos.new()
	inst.track_num = _track_num
	inst.node_index = _node_index
	inst.dir = _dir
	return inst

## Start on a given running track of any network, e.g. a tram running track. Keeps the track's
## address (domain + number), not the track itself.
static func of_track(track: RailTrackData, _node_index: int, _dir: Enums.PathDirection) -> VehicleStartPos:
	var inst := VehicleStartPos.of(track.num, _node_index, _dir)
	inst.infr_domain = track.infr_domain
	return inst

## The start track, from its network. Null when that network isn't loaded or has no such track.
func track() -> RailTrackData:
	return RailTrackData.find_in(self.infr_domain, self.track_num)

## The start node, or null when the track or the node doesn't exist.
func start_node() -> RailNodeData:
	var start_track: RailTrackData = self.track()
	return start_track.get_rail_node(self.node_index) if start_track != null and start_track.has_node_index(self.node_index) else null
