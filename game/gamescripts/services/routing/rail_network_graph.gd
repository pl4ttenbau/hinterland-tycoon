## Directed rail network: one vertex per track and direction of travel.
##
## A train travelling a track can only leave through the junction ahead of it, and only onto
## the tracks that junction can connect to the one it arrived on: root to any branch, a branch
## back to the root, never branch to branch. Joints between tracks of incompatible gauges are
## left out. The graph describes topology only; current switch settings do not change it.
##
## Reversing: built with `reverse_at_track_ends` (railway trains, train routing step 3a), a train that
## cannot go on at the end of a track (a buffer stop, a gauge break, a branch-to-branch dead end)
## reverses there: an edge from the track to the same track travelled the other way. Trams turn round
## through U-turn tracks instead, so their graph has no such edges. Reversing in place at a stop or a
## marker is not an edge either: it is where one leg of a route ends and the next begins (step 3b).
class_name RailNetworkGraph extends RefCounted

## What one reversal costs a path search, in metres of track: stopping, changing ends and pulling away
## again take about as long as running this far, so a short way round beats a reversal.
const REVERSAL_COST: float = 500.0

class Graph extends AStar3D:
	## Vertex id -> length of its track; entering a vertex costs travelling its whole track.
	var lengths: Dictionary = {}
	func _compute_cost(from_id: int, to_id: int) -> float:
		# A reversal travels the same track back in full, plus what turning round costs.
		return lengths[to_id] + (REVERSAL_COST if RailNetworkGraph.is_reversal(from_id, to_id) else 0.0)

var _graph := Graph.new()
var _tracks: Dictionary = {}

#region Vertex ids
## Track numbers are non-negative, so ids are too, as AStar3D requires.
static func vertex_id(track_num: int, direction: Enums.PathDirection) -> int:
	return track_num * 2 + (1 if direction == Enums.PathDirection.TRACK_NODES_DECREASE else 0)

static func vertex_track_num(id: int) -> int:
	return id >> 1

static func vertex_direction(id: int) -> Enums.PathDirection:
	return Enums.PathDirection.TRACK_NODES_DECREASE if (id & 1) == 1 else Enums.PathDirection.TRACK_NODES_INCREASE

## Whether going from one vertex to the other turns round: the same track, the other way.
static func is_reversal(from_id: int, to_id: int) -> bool:
	return from_id != to_id and from_id >> 1 == to_id >> 1
#endregion

## Rebuild once when the network changes; the graph keeps no reference to switch settings.
## `reverse_at_track_ends`: add a reversal wherever a track leads nowhere (see the class comment).
func build(tracks: Array[RailTrackData], reverse_at_track_ends: bool = false) -> void:
	_graph.clear()
	_graph.lengths.clear()
	_tracks.clear()
	for track: RailTrackData in tracks:
		if track.num < 0 or track.nodes.size() < 2:
			continue
		if track.curve == null:
			track.build_curve()
		_tracks[track.num] = track
		var length: float = track.curve.get_baked_length()
		for direction: Enums.PathDirection in [Enums.PathDirection.TRACK_NODES_INCREASE, Enums.PathDirection.TRACK_NODES_DECREASE]:
			var id: int = vertex_id(track.num, direction)
			## The exit position keeps straight-line distance an admissible heuristic.
			_graph.add_point(id, _exit_node(track, direction).position)
			_graph.lengths[id] = length
	for track: RailTrackData in _tracks.values():
		for direction: Enums.PathDirection in [Enums.PathDirection.TRACK_NODES_INCREASE, Enums.PathDirection.TRACK_NODES_DECREASE]:
			var from_id: int = vertex_id(track.num, direction)
			var next_ids: Array[int] = _transitions(track, direction)
			for to_id: int in next_ids:
				_graph.connect_points(from_id, to_id, false)
			if reverse_at_track_ends and next_ids.is_empty():
				_graph.connect_points(from_id, from_id ^ 1, false)

static func _exit_node(track: RailTrackData, direction: Enums.PathDirection) -> RailNodeData:
	return track.nodes[0] if direction == Enums.PathDirection.TRACK_NODES_DECREASE else track.get_end_node()

## Vertices a train can continue onto after travelling `track` in `direction`.
func _transitions(track: RailTrackData, direction: Enums.PathDirection) -> Array[int]:
	var result: Array[int] = []
	var exit: RailNodeData = _exit_node(track, direction)
	var junction: RailJunctionData = exit.junction()
	if junction == null:
		return result
	for next_num: int in junction.get_exit_track_nums(track.num):
		var next_track: RailTrackData = _tracks.get(next_num)
		var leg: RailJunctionArm = junction.get_node_fork(next_num)
		if next_track == null or leg == null:
			continue
		if not InfrType.rail_gauges_compatible(track.infr_type_key, next_track.infr_type_key):
			continue
		## Entering at the last node means travelling against node order.
		var next_direction: Enums.PathDirection = Enums.PathDirection.TRACK_NODES_DECREASE if leg.railNode.is_last() else Enums.PathDirection.TRACK_NODES_INCREASE
		result.append(vertex_id(next_num, next_direction))
	return result

#region Queries
## The track with this number, as the graph was built from it, or null.
func get_track(track_num: int) -> RailTrackData:
	return _tracks.get(track_num)

func has_vertex(id: int) -> bool:
	return _graph.has_point(id)

func vertex_count() -> int:
	return _graph.get_point_count()

## Sorted, because AStar3D does not keep connection order.
func get_successors(id: int) -> Array[int]:
	var result: Array[int] = []
	if _graph.has_point(id):
		for next_id: int in _graph.get_point_connections(id):
			result.append(next_id)
		result.sort()
	return result

## Shortest sequence of directed tracks from one vertex to another, both included; empty if unreachable.
func find_path(from_id: int, to_id: int) -> Array[int]:
	var result: Array[int] = []
	if not _graph.has_point(from_id) or not _graph.has_point(to_id):
		return result
	for id: int in _graph.get_id_path(from_id, to_id):
		result.append(id)
	return result

## How many times the path turns round (consecutive vertices of the same track).
static func reversal_count(path: Array[int]) -> int:
	var count: int = 0
	for index: int in range(path.size() - 1):
		if is_reversal(path[index], path[index + 1]):
			count += 1
	return count

## Total length of every track in the path, including the first and last.
func path_length(path: Array[int]) -> float:
	var length: float = 0.0
	for id: int in path:
		length += _graph.lengths.get(id, 0.0)
	return length
#endregion
