## The way from one place on the track network to another, for automatic driving: which tracks to run
## along, in which direction, how far it is, and which switches must be set on the way.
##
## Found over a RailNetworkGraph (one vertex per track and direction of travel). Domain-neutral: it
## works on the tram network (TramTrackNetwork.graph()) and will work on railway track the same way.
## Reversing is not part of a path; a tram turns round by driving through a U-turn track, which the
## graph knows like any other track.
##
## Switch settings: wherever the path arrives at a switch on its static arm, the switch must be set
## to the movable arm the path continues on. Arriving on a movable arm needs no setting (the switch
## always leads back to its static arm), so those switches are not listed. Settings are only applied
## when asked (apply_switches()), so a path can be planned without changing the network.
class_name RailRoutePath extends RefCounted

## The directed tracks to travel, as RailNetworkGraph vertex ids, from the start point's track to the
## target point's track, both included.
var vertices: Array[int] = []
## Metres from the start point to the target point along the path.
var length: float = 0.0
## The switches to set, as [RailJunctionData, track number of the movable arm to set], in the order
## the path reaches them.
var switch_settings: Array[Array] = []

## The shortest path from `from` to `to`, or null when the target cannot be reached driving forwards.
## A target behind the start on the same track (or the start's track itself, but the other way) needs
## a way round, through U-turns or a loop.
static func find(graph: RailNetworkGraph, from: TrackStopPoint, to: TrackStopPoint) -> RailRoutePath:
	if graph == null or not graph.has_vertex(from.vertex_id()) or not graph.has_vertex(to.vertex_id()):
		return null
	var path := RailRoutePath.new()
	if from.is_ahead_on_track(to):
		path.vertices.append(from.vertex_id())
		path.length = absf(to.offset - from.offset)
		return path
	# Leave the start track first, then search from every track it can continue on: the target may
	# also lie on the start track itself, behind the start, reached again after a way round.
	var best: Array[int] = []
	var best_length: float = INF
	for next: int in graph.get_successors(from.vertex_id()):
		var rest: Array[int] = graph.find_path(next, to.vertex_id())
		if rest.is_empty():
			continue
		# Whole tracks in between, then only the part of the target's track up to the target.
		var between: float = graph.path_length(rest.slice(0, rest.size() - 1))
		var total: float = from.remaining_on_track() + between + to.into_track()
		if total < best_length:
			best_length = total
			best = rest
	if best.is_empty():
		return null
	path.vertices.append(from.vertex_id())
	path.vertices.append_array(best)
	path.length = best_length
	path.switch_settings = RailRoutePath._switches_on(graph, path.vertices)
	return path

## The switches along `vertices` that must be set: those the path enters on their static arm.
static func _switches_on(graph: RailNetworkGraph, vertices: Array[int]) -> Array[Array]:
	var settings: Array[Array] = []
	for index: int in range(vertices.size() - 1):
		var track: RailTrackData = graph.get_track(RailNetworkGraph.vertex_track_num(vertices[index]))
		var travel: Enums.PathDirection = RailNetworkGraph.vertex_direction(vertices[index])
		var exit: RailNodeData = track.get_end_node() if travel == Enums.PathDirection.TRACK_NODES_INCREASE else track.get_rail_node(0)
		var junction: RailJunctionData = exit.junction()
		if junction == null or not junction.is_changable() or junction.get_root_track_num() != track.num:
			continue
		settings.append([junction, RailNetworkGraph.vertex_track_num(vertices[index + 1])])
	return settings

## Set every switch on the path so a vehicle following it takes the planned way.
func apply_switches() -> void:
	for setting: Array in self.switch_settings:
		var junction: RailJunctionData = setting[0]
		junction.set_connected_track(setting[1])

## The directed tracks of the path as [RailTrackData, Enums.PathDirection] pairs, for display and tests.
func steps(graph: RailNetworkGraph) -> Array[Array]:
	var result: Array[Array] = []
	for id: int in self.vertices:
		result.append([graph.get_track(RailNetworkGraph.vertex_track_num(id)), RailNetworkGraph.vertex_direction(id)])
	return result
