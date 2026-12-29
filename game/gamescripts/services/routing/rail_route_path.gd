## The way from one place on the track network to another, for automatic driving: which tracks to run
## along, in which direction, how far it is, and which switches must be set on the way.
##
## Found over a RailNetworkGraph (one vertex per track and direction of travel). Domain-neutral: it
## works on the tram network (TramTrackNetwork.graph()) and on railway track (RailsLoader).
## A tram turns round by driving through a U-turn track, which the graph knows like any other track.
## A railway train may turn round where a track leads nowhere, when its graph has reversal edges
## (train routing step 3a): the path then lists the same track twice, once each way, and `reversals`
## says where the train turns.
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
## The switches to set, in the order the path reaches them.
var switch_settings: Array[SwitchSetting] = []
## Where the path turns round, in order: the end of the track it runs into, travelling towards that end.
## Empty on graphs without reversal edges.
var reversals: Array[TrackStopPoint] = []
## Metres along the path from its start point to each of `reversals`.
var reversal_metres: Array[float] = []
## Where the path starts and ends.
var from_point: TrackStopPoint
var to_point: TrackStopPoint
## The track of each of `vertices`, so the path can be drawn without the graph (points()).
var tracks: Array[RailTrackData] = []

## Metres between two of the points() on a track.
const POINT_SPACING: float = 5.0

## One switch the path enters on its static arm and the movable arm it must be set to.
class SwitchSetting extends RefCounted:
	var junction: RailJunctionData
	## Track number of the movable arm the path continues on.
	var movable_track_num: int
	## The track the path arrives on (the switch's static arm) and the direction it travels there,
	## so a vehicle can wait on it, short of the switch, while the switch cannot be set.
	var approach_track: RailTrackData
	var approach_direction: Enums.PathDirection
	## Metres along the path from its start point to the switch.
	var metres_from_start: float

	## Whether the switch already leads to the planned arm.
	func is_set() -> bool:
		return junction.setting.current != null and junction.setting.current.connected == movable_track_num

	## Where a vehicle's centre waits for the switch: `clearance` metres short of it on the approach.
	func waiting_point(clearance: float) -> TrackStopPoint:
		var length: float = approach_track.curve.get_baked_length()
		var increasing: bool = approach_direction == Enums.PathDirection.TRACK_NODES_INCREASE
		var offset: float = clampf(length - clearance if increasing else clearance, 0.0, length)
		return TrackStopPoint.of(approach_track, offset, approach_direction)

## The shortest path from `from` to `to`, or null when the target cannot be reached driving forwards.
## A target behind the start on the same track (or the start's track itself, but the other way) needs
## a way round, through U-turns, a loop or (railway graphs) reversals at track ends. Each reversal
## counts RailNetworkGraph.REVERSAL_COST extra when ways are compared, but not in `length`.
static func find(graph: RailNetworkGraph, from: TrackStopPoint, to: TrackStopPoint) -> RailRoutePath:
	if graph == null or not graph.has_vertex(from.vertex_id()) or not graph.has_vertex(to.vertex_id()):
		return null
	var path := RailRoutePath.new()
	path.from_point = from
	path.to_point = to
	if from.is_ahead_on_track(to):
		path.vertices.append(from.vertex_id())
		path.tracks.append(from.track)
		path.length = absf(to.offset - from.offset)
		return path
	# Leave the start track first, then search from every track it can continue on: the target may
	# also lie on the start track itself, behind the start, reached again after a way round.
	var best: Array[int] = []
	var best_length: float = INF
	var best_cost: float = INF
	for next: int in graph.get_successors(from.vertex_id()):
		var rest: Array[int] = graph.find_path(next, to.vertex_id())
		if rest.is_empty():
			continue
		# Whole tracks in between, then only the part of the target's track up to the target.
		var between: float = graph.path_length(rest.slice(0, rest.size() - 1))
		var total: float = from.remaining_on_track() + between + to.into_track()
		var whole: Array[int] = [from.vertex_id()]
		whole.append_array(rest)
		var turns: int = RailNetworkGraph.reversal_count(whole)
		var cost: float = total + turns * RailNetworkGraph.REVERSAL_COST
		if cost < best_cost:
			best_cost = cost
			best_length = total
			best = rest
	if best.is_empty():
		return null
	path.vertices.append(from.vertex_id())
	path.vertices.append_array(best)
	for id: int in path.vertices:
		path.tracks.append(graph.get_track(RailNetworkGraph.vertex_track_num(id)))
	path.length = best_length
	path.switch_settings = RailRoutePath._switches_on(graph, path.vertices, from.remaining_on_track())
	path.reversals = RailRoutePath._reversals_on(graph, path.vertices)
	var metres: float = from.remaining_on_track()
	for index: int in range(path.vertices.size() - 1):
		if index > 0:
			metres += graph.get_track(RailNetworkGraph.vertex_track_num(path.vertices[index])).curve.get_baked_length()
		if RailNetworkGraph.is_reversal(path.vertices[index], path.vertices[index + 1]):
			path.reversal_metres.append(metres)
	return path

## Where `vertices` turn round: the far end of each track that is followed by itself the other way.
static func _reversals_on(graph: RailNetworkGraph, vertices: Array[int]) -> Array[TrackStopPoint]:
	var turns: Array[TrackStopPoint] = []
	for index: int in range(vertices.size() - 1):
		if not RailNetworkGraph.is_reversal(vertices[index], vertices[index + 1]):
			continue
		var track: RailTrackData = graph.get_track(RailNetworkGraph.vertex_track_num(vertices[index]))
		var travel: Enums.PathDirection = RailNetworkGraph.vertex_direction(vertices[index])
		var end: float = track.curve.get_baked_length() if travel == Enums.PathDirection.TRACK_NODES_INCREASE else 0.0
		turns.append(TrackStopPoint.of(track, end, travel))
	return turns

## The switches along `vertices` that must be set: those the path enters on their static arm.
## `first_leg` is the metres from the start point to the end of the first track.
static func _switches_on(graph: RailNetworkGraph, vertices: Array[int], first_leg: float) -> Array[SwitchSetting]:
	var settings: Array[SwitchSetting] = []
	var metres: float = first_leg
	for index: int in range(vertices.size() - 1):
		var track: RailTrackData = graph.get_track(RailNetworkGraph.vertex_track_num(vertices[index]))
		var travel: Enums.PathDirection = RailNetworkGraph.vertex_direction(vertices[index])
		if index > 0:
			metres += track.curve.get_baked_length()
		# Turning round at a track end crosses no switch, even where a junction leads nowhere on.
		if RailNetworkGraph.is_reversal(vertices[index], vertices[index + 1]):
			continue
		var exit: RailNodeData = track.get_end_node() if travel == Enums.PathDirection.TRACK_NODES_INCREASE else track.get_rail_node(0)
		var junction: RailJunctionData = exit.junction()
		if junction == null or not junction.is_changable() or junction.get_root_track_num() != track.num:
			continue
		var setting := SwitchSetting.new()
		setting.junction = junction
		setting.movable_track_num = RailNetworkGraph.vertex_track_num(vertices[index + 1])
		setting.approach_track = track
		setting.approach_direction = travel
		setting.metres_from_start = metres
		settings.append(setting)
	return settings

## The way as a line through the world, from start to target point, e.g. for the minimap.
func points() -> PackedVector3Array:
	var line: PackedVector3Array = []
	for index: int in range(vertices.size()):
		var curve: Curve3D = tracks[index].curve
		var track_length: float = curve.get_baked_length()
		var increasing: bool = RailNetworkGraph.vertex_direction(vertices[index]) == Enums.PathDirection.TRACK_NODES_INCREASE
		var start: float = 0.0 if increasing else track_length
		var end: float = track_length - start
		if index == 0:
			start = from_point.offset
		if index == vertices.size() - 1:
			end = to_point.offset
		var pieces: int = maxi(1, ceili(absf(end - start) / POINT_SPACING))
		for piece: int in range(pieces + 1):
			line.append(curve.sample_baked(lerpf(start, end, float(piece) / pieces), true))
	return line

## Set every switch on the path so a vehicle following it takes the planned way. Switches already
## set are left alone: setting a switch tells every train whose route crosses it to rebuild that
## route, and a train standing on the switch derails (ActiveRailVehiclePath._on_fork_changed()).
## Automatic driving sets switches one by one instead, as it reaches them (AbstractRailPlanExecutor).
func apply_switches() -> void:
	for setting: SwitchSetting in self.switch_settings:
		if not setting.is_set():
			setting.junction.set_connected_track(setting.movable_track_num)

## The directed tracks of the path as [RailTrackData, Enums.PathDirection] pairs, for display and tests.
func steps(graph: RailNetworkGraph) -> Array[Array]:
	var result: Array[Array] = []
	for id: int in self.vertices:
		result.append([graph.get_track(RailNetworkGraph.vertex_track_num(id)), RailNetworkGraph.vertex_direction(id)])
	return result
