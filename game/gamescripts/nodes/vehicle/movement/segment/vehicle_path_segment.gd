class_name VehiclePathSegment extends Resource

@export var infr_domain: StringName = EnumInfrDomain.RAIL
@export var track_num: int

@export var movement_dir: Enums.PathDirection

@export var continues: bool = false
@export var next: VehiclePathSegment
## Held weakly: `next` already links the pair, so a strong back-reference would form a cycle, and two
## segments linked to each other (with their start and end nodes) would never be freed. Whoever needs
## the segments keeps them (ActiveRailVehiclePath.segments); a segment alone does not keep its
## predecessor alive. Not exported: segments are runtime data and never saved.
var previous: VehiclePathSegment:
	set(value):
		_previous = weakref(value) if value != null else null
	get():
		return _previous.get_ref() if _previous != null else null
var _previous: WeakRef = null

@export var start_node: RailNodeData
@export var end_node: RailNodeData

static func of_rail(_track_num: int, _dir: Enums.PathDirection) -> VehiclePathSegment:
	return VehiclePathSegment.of(EnumInfrDomain.RAIL, _track_num, _dir)

## A segment on the track that `track` is: rail or tram running track, by the track's own domain.
static func of_track(track: RailTrackData, _dir: Enums.PathDirection) -> VehiclePathSegment:
	return VehiclePathSegment.of(track.infr_domain, track.num, _dir)

## Track numbers are only unique within their domain (tram running tracks start at 0 like rails), so a
## segment always names both.
static func of(_domain: StringName, _track_num: int, _dir: Enums.PathDirection) -> VehiclePathSegment:
	var inst: VehiclePathSegment = VehiclePathSegment.new()
	inst.infr_domain = _domain
	inst.track_num = _track_num
	inst.movement_dir = _dir
	# look for start and end node
	inst.start_node = inst.get_first_node_directionally(_dir)
	inst.end_node = inst.get_last_node_directionally(_dir)
	
	return inst

## The track this segment runs on: a railway track, or a tram running track (also RailTrackData).
func as_rail_track() -> RailTrackData:
	return VehiclePathSegment.find_track(self.infr_domain, self.track_num)

## Look a running track up in its own network. Null when that network isn't loaded.
static func find_track(domain: StringName, num: int) -> RailTrackData:
	match domain:
		EnumInfrDomain.TRAM:
			var trams: TramTracksLoader = Managers.tram_tracks
			return trams.network.find(num) if is_instance_valid(trams) and trams.network != null else null
		_:
			return RailTrackData.get_by_num(num)

## Whether both segments run on the same track. Compare this way, never by track_num alone: a tram
## running track and a railway track can have the same number.
func same_track(other: VehiclePathSegment) -> bool:
	return other != null and other.track_num == self.track_num and other.infr_domain == self.infr_domain

## Whether this segment runs on railway track, where rail signals, depots and rail tools apply.
func is_rail() -> bool:
	return self.infr_domain == EnumInfrDomain.RAIL

func reverse():
	self.movement_dir = PathCurveUtils.get_reversed_direction(self.movement_dir)
	# switch start & end node
	var old_start_node: RailNodeData = self.start_node
	var old_end_node: RailNodeData = self.end_node
	self.start_node = old_end_node
	self.end_node = old_start_node

#region Section Nodes
## returns list of this Segment's rail nodes, ordered in this Segment's movement direction
func get_nodes_directionally() -> Array[RailNodeData]:
	var rail_nodes: Array[RailNodeData] = self.as_rail_track().nodes
	var sorted_node_list: Array[RailNodeData] = []
	if self.movement_dir == Enums.PathDirection.TRACK_NODES_DECREASE:
		 # iterate & add backwards
		for i in self.as_rail_track().nodes.size():
			sorted_node_list.append(rail_nodes[-i-1])
	else:
		return rail_nodes # add forwards
	return sorted_node_list

## dont get confused here - the last node backwards is 0, the last node forwards is length - 1
func get_last_node_directionally(track_dir: Enums.PathDirection) -> RailNodeData:
	var rail_nodes: Array[RailNodeData] = self.as_rail_track().nodes
	if track_dir == Enums.PathDirection.TRACK_NODES_DECREASE:
		return rail_nodes[0]
	else:
		return rail_nodes[rail_nodes.size() -1]

func get_first_node_directionally(track_dir: Enums.PathDirection) -> RailNodeData:
	var rail_nodes: Array[RailNodeData] = self.as_rail_track().nodes
	if track_dir == Enums.PathDirection.TRACK_NODES_DECREASE:
		return rail_nodes[rail_nodes.size() -1]
	else:
		return rail_nodes[0]
#endregion
