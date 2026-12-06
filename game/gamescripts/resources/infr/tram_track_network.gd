## The tracks trams actually run on, built from the map's tram tracks (one TramTrackData per road).
##
## TramTrackData is what the map author places: "this road carries tram track". This network turns
## that into drivable track, the same way rails are built:
##
## - Running tracks. Every tram road is double track for now: two running tracks, TRACK_OFFSET to
##   each side of the road centre, on the road surface. Trams keep right: the right-hand track (seen
##   in the road's node order) is driven in node order, the left-hand one against it. Both keep the
##   road's node order, so "right" and "left" mean the same along the whole road.
## - Meetings. Every place where tram track ends meet is one TramMeeting, and its kind decides how the
##   tracks there are connected (see TramMeeting.Kind):
##   - LINE_END: nothing else is there, so a U-turn track joins the right-hand track to the left-hand
##     one, along the centreline of the U-turn endcap mesh that TramTrack3D shows.
##   - JOINT: exactly two roads meet end to end, so each running track continues into the next road's
##     track on the same side: the track arriving at the meeting joins the one leaving it. That follows
##     from right-hand running alone, so roads drawn either way round, at any angle, keep trams right.
##     Where the roads meet at an angle (a corner, see corner_clearance()), both roads' running tracks
##     stop short of the meeting and a curved corner track joins each pair, see _connect_corner().
##     Square-cut tiles meeting at an angle would leave a gap on the outer rail and an overlap on the
##     inner one; the corner tracks are drawn like the T's turns, so what is drawn is what is driven.
##   - FORK: more roads meet, or a road ends at another road's middle. A T (three road ends, see
##     TramMeeting.t_parts()) gets through pieces, turn connectors and switches, see _connect_fork().
##     Other forks stay open: a tram stops there.
##
## Everything is plain rail data: 1000 mm RailTrackData joined by RailJunctionData. So the rail
## movement (Train3D, ActiveRailVehiclePath), switches and signal blocks can later drive trams
## unchanged. The tracks live only in this network, never in the rail store, so rail tools, rail
## drawing and rail erasing don't see them.
##
## Built when the tram tracks load and never saved: tram_tracks.json stays the authored source.
class_name TramTrackNetwork extends RefCounted

#region Geometry constants
## Distance of each track centreline from the road centre (matches the track meshes).
const TRACK_OFFSET: float = 1.2
## Tram track ends closer than this to each other, or to another track's node, meet there. Roads meet
## at shared nodes, so their tram tracks do too; the margin covers roads that end almost there.
const JOIN_DISTANCE: float = 1.5
## Length of the U-turn endcap along the road: at a line end the running tracks stop this far before
## the end, where the endcap's straight open ends begin.
const ENDCAP_LENGTH: float = 6.0
## Centre of the U-turn semicircle, measured from the line end into the line. Taken from the endcap
## mesh: its inner rails close 1.0 m and its outer rails 0.0 m inside the end, each 0.5 m from the
## centreline, so the centreline (radius TRACK_OFFSET) turns around a point 1.7 m inside.
const LOOP_CENTRE: float = 1.7
## Spacing of running track nodes; short enough to follow road bends closely.
const POINT_SPACING: float = 2.0
## Segments of the U-turn semicircle.
const ARC_STEPS: int = 12
## At a T fork all three roads' running tracks stop this far before the meeting. The room between
## takes the through pieces of the main road and the curves turning into and out of the side road, so
## those curves don't get sharper than a U-turn.
const FORK_CLEARANCE: float = 6.0
## Spacing of the nodes of through pieces and turn connectors at a fork, and of corner tracks.
const CONNECTOR_SPACING: float = 1.0
## Corners (see corner_clearance()): joints bending less than this stay plain, their tiles meet
## square and the small gap on the outer rail is invisible. In degrees.
const CORNER_MIN_BEND_DEGREES: float = 3.0
## Radius of the road centreline round a corner. The clearance follows from it (radius × tan(bend/2)),
## so every corner turns about as tightly; the inner track turns 1.2 m tighter, the outer 1.2 m wider.
## Tight, like the T's turns (FORK_CLEARANCE), because town roads are short: at 12 m the Knieper stop
## (24 m along the 31 m road 355, which has corners at both ends) would lie inside the clearance.
const CORNER_RADIUS: float = 8.0
## The clearance never exceeds this, nor CORNER_ROAD_SHARE of the shorter road, so very sharp corners
## and short roads still leave straight running track between their ends.
const CORNER_MAX_CLEARANCE: float = 10.0
const CORNER_ROAD_SHARE: float = 0.4
## How far a road stop may lie from the running track, after projecting it sideways, and still count
## as a stop on it (see stop_points()). Beyond this the stop is in a clearance with no running track.
const STOP_SNAP_DISTANCE: float = 1.0
## Running tracks shorter than this are not built: a road too short for its two endcaps.
const MIN_TRACK_LENGTH: float = 1.0
## All tram track is metre gauge (see TramTrackData).
const GAUGE_KEY: String = "1000_MM"
## Height of the rail head above the running track curve. The curve lies on the road surface and the
## grooved rails sit right on it (the track meshes are 0.065 m high), instead of on ballast.
const RAIL_HEAD_HEIGHT: float = 0.065
#endregion

## Running and U-turn tracks by their own number. These numbers are only unique within this network:
## they are not tram track numbers, and they may repeat rail track numbers.
var tracks: Dictionary[int, RailTrackData] = {}
## All junctions: joints, U-turn joints and switches.
var junctions: Array[RailJunctionData] = []
## The switches where a tram really chooses: it arrives on the static arm and can go on along either
## movable arm (see _switch()). Only these get a clickable view (RailJunction3D). The other switches of a fork are
## trailing ones, passed whatever their setting, so the player never needs to set them.
var facing_switches: Array[RailJunctionData] = []
## The tracks the network adds at T forks: through pieces and turns. They lie in the room the
## road's running tracks leave free there (FORK_CLEARANCE), and TramConnector3D draws them.
var fork_tracks: Array[RailTrackData] = []
## The curved tracks round corners (two per corner, one each way), drawn by TramConnector3D too.
var corner_tracks: Array[RailTrackData] = []
## Where tram track ends meet, and how they are connected there.
var meetings: Array[TramMeeting] = []
## Tram track num -> [right-hand running track, left-hand running track].
var _sides: Dictionary[int, Array] = {}
## Road num -> the tram track on it (one per road for now), to find where trams stop at road stops.
var _by_road: Dictionary[int, TramTrackData] = {}
## Route finding over the running tracks, built on first use (see graph()).
var _graph: RailNetworkGraph = null

#region Lookup
func find(num: int) -> RailTrackData:
	return self.tracks.get(num)

func get_all() -> Array[RailTrackData]:
	var all: Array[RailTrackData] = []
	all.assign(self.tracks.values())
	return all

## The track driven in the road's node order, or null if the road got no running tracks.
func right_track(tram_track_num: int) -> RailTrackData:
	return self._sides[tram_track_num][0] if self._sides.has(tram_track_num) else null

## The track driven against the road's node order, or null if the road got no running tracks.
func left_track(tram_track_num: int) -> RailTrackData:
	return self._sides[tram_track_num][1] if self._sides.has(tram_track_num) else null

## The meeting at one end of a tram track.
func meeting_at(tram_track_num: int, at_last: bool) -> TramMeeting:
	for meeting: TramMeeting in self.meetings:
		if meeting.has_end(tram_track_num, at_last):
			return meeting
	return null

## The directed graph of all tracks of this network, for route finding (RailRoutePath). Built on first
## use; the network never changes after build(), so it is never rebuilt.
func graph() -> RailNetworkGraph:
	if self._graph == null:
		self._graph = RailNetworkGraph.new()
		self._graph.build(self.get_all())
	return self._graph

## Where trams stand at a road stop: one TrackStopPoint per direction the stop serves, on the running
## track trams use in that direction. Trams keep right, so a stop served in the road's node order lies
## on the right-hand track (driven in node order), one served against it on the left-hand track
## (driven against it); a stop for both directions gets both.
##
## The stop's place on its road is projected sideways onto the running track, so the tram's centre
## stands level with the stop. Empty when the road carries no tram track, or the stop lies where the
## road has no running track (within a U-turn or fork clearance, or on a road too short for track).
func stop_points(stop: RoadStationData) -> Array[TrackStopPoint]:
	var points: Array[TrackStopPoint] = []
	var tram: TramTrackData = self._by_road.get(stop.road_num)
	if tram == null or stop.anchor == null or not self._sides.has(tram.num):
		return points
	var curve: Curve3D = tram.ensure_curve()
	var along: float = stop.anchor.curve_offset(tram)
	if along < 0.0:
		return points
	var centre: Vector3 = curve.sample_baked(along, true) + Vector3.UP * tram.surface_height()
	var right_side: Vector3 = TramTrackShapes.right_of(curve, along) * TRACK_OFFSET
	var served: Array[Enums.PathDirection] = []
	if stop.direction != Enums.RoadStopDirection.ROAD_NODES_DECREASE:
		served.append(Enums.PathDirection.TRACK_NODES_INCREASE)
	if stop.direction != Enums.RoadStopDirection.ROAD_NODES_INCREASE:
		served.append(Enums.PathDirection.TRACK_NODES_DECREASE)
	for travel: Enums.PathDirection in served:
		var increasing: bool = travel == Enums.PathDirection.TRACK_NODES_INCREASE
		var track: RailTrackData = self.right_track(tram.num) if increasing else self.left_track(tram.num)
		var target: Vector3 = centre + (right_side if increasing else -right_side)
		var offset: float = track.curve.get_closest_offset(target)
		# The nearest point lies on the track's end when the stop is beyond it (in a clearance).
		if track.curve.sample_baked(offset, true).distance_to(target) > STOP_SNAP_DISTANCE:
			continue
		points.append(TrackStopPoint.of(track, offset, travel))
	return points

## Whether one end of a tram track is a line end, where TramTrack3D shows a U-turn endcap.
func is_capped(tram_track_num: int, at_last: bool) -> bool:
	var meeting: TramMeeting = self.meeting_at(tram_track_num, at_last)
	return meeting != null and meeting.kind() == TramMeeting.Kind.LINE_END

## How far before one end of a tram track its running tracks stop: the endcap length at a line end,
## FORK_CLEARANCE at a T fork, the corner clearance at a corner, nothing at a straight joint.
func end_trim(tram_track_num: int, at_last: bool) -> float:
	var meeting: TramMeeting = self.meeting_at(tram_track_num, at_last)
	if meeting == null:
		return 0.0
	match meeting.kind():
		TramMeeting.Kind.LINE_END:
			return ENDCAP_LENGTH
		TramMeeting.Kind.JOINT:
			return TramTrackNetwork.corner_clearance(meeting)
	return FORK_CLEARANCE if not meeting.t_parts().is_empty() else 0.0

## How far both roads' running tracks stop before a joint that is a corner, or 0 for a straight
## joint (bend below CORNER_MIN_BEND_DEGREES) and other meetings. Room for a curve of CORNER_RADIUS:
## radius × tan(bend / 2), which is where a circle of that radius touches both road centrelines.
## Capped at CORNER_MAX_CLEARANCE and CORNER_ROAD_SHARE of the shorter road. Examples at 8 m:
## 9° -> 0.6 m, 73° -> 5.9 m, 90° -> 8 m, 104° -> 10 m (capped from 10.2 m).
static func corner_clearance(meeting: TramMeeting) -> float:
	var bend: float = meeting.bend()
	if bend < deg_to_rad(CORNER_MIN_BEND_DEGREES):
		return 0.0
	var shorter: float = INF
	for end: TramTrackEnd in meeting.ends:
		shorter = minf(shorter, end.tram.ensure_curve().get_baked_length())
	return minf(CORNER_RADIUS * tan(bend / 2.0), minf(CORNER_MAX_CLEARANCE, shorter * CORNER_ROAD_SHARE))

## Whether a meeting is a corner: a joint whose running tracks stop short (corner_clearance() > 0).
static func is_corner(meeting: TramMeeting) -> bool:
	return meeting.kind() == TramMeeting.Kind.JOINT and TramTrackNetwork.corner_clearance(meeting) > 0.0
#endregion

#region Building
## Build the whole network. The order matters:
## 1. meetings first: whether an end is a line end or a T decides where its running tracks stop;
## 2. running tracks, as nodes only;
## 3. straight joints move the meeting node pairs onto one point, so they come before any curve is
##    built (corners don't: their corner tracks bridge the gap instead);
## 4. curves, then the junctions of the joints;
## 5. U-turns, T forks and corners, which need the finished running track ends.
static func build(tram_tracks: Array[TramTrackData]) -> TramTrackNetwork:
	var network := TramTrackNetwork.new()
	network.meetings = TramTrackNetwork.find_meetings(tram_tracks)
	for track: TramTrackData in tram_tracks:
		network._by_road[track.road_num] = track
		network._add_running_tracks(track, network.end_trim(track.num, false), network.end_trim(track.num, true))
	var joint_pairs: Array[Array] = []
	for meeting: TramMeeting in network.meetings:
		if meeting.kind() == TramMeeting.Kind.JOINT and not TramTrackNetwork.is_corner(meeting):
			joint_pairs.append_array(network._pair_joint(meeting))
	for track: RailTrackData in network.tracks.values():
		track.build_curve()
	for pair: Array in joint_pairs:
		network._join(pair[0], pair[1])
	for meeting: TramMeeting in network.meetings:
		match meeting.kind():
			TramMeeting.Kind.LINE_END:
				network._add_uturn(meeting.ends[0])
			TramMeeting.Kind.FORK:
				network._connect_fork(meeting)
			TramMeeting.Kind.JOINT:
				if TramTrackNetwork.is_corner(meeting):
					network._connect_corner(meeting)
	return network

## Group the ends of all tram tracks into meetings. An end joins the first meeting whose position is
## within JOIN_DISTANCE, otherwise it starts a new one. Then every meeting notes the tracks passing
## through it: those with a middle node there (a road ending at another road's middle).
static func find_meetings(tram_tracks: Array[TramTrackData]) -> Array[TramMeeting]:
	var found: Array[TramMeeting] = []
	for track: TramTrackData in tram_tracks:
		for at_last: bool in [false, true]:
			var pos: Vector3 = (track.last_node() if at_last else track.first_node()).position
			var meeting: TramMeeting = null
			for candidate: TramMeeting in found:
				if candidate.position.distance_to(pos) <= JOIN_DISTANCE:
					meeting = candidate
					break
			if meeting == null:
				meeting = TramMeeting.at(pos)
				found.append(meeting)
			meeting.add_end(track, at_last)
	for meeting: TramMeeting in found:
		for track: TramTrackData in tram_tracks:
			# A road's own nodes near its end don't count: only other roads pass through.
			if meeting.has_track(track.num) or not track.is_near(meeting.position, JOIN_DISTANCE):
				continue
			for node: AbstractInfrNode in track.nodes:
				if not node.is_first() and not node.is_last() and node.position.distance_to(meeting.position) <= JOIN_DISTANCE:
					meeting.through.append(track)
					break
	return found

## The road's two running tracks, sampled every POINT_SPACING along the road curve and moved
## TRACK_OFFSET to each side. Each end is cut back by its trim (see end_trim()): at a line end the
## U-turn covers the rest, at a T fork the fork's own tracks do.
func _add_running_tracks(tram: TramTrackData, trim_start: float, trim_end: float) -> void:
	var curve: Curve3D = tram.ensure_curve()
	var from: float = trim_start
	var to: float = curve.get_baked_length() - trim_end
	if to - from < MIN_TRACK_LENGTH:
		push_warning("Tram track %d is too short for its U-turns and forks; trams cannot run on it" % tram.num)
		return
	var height: float = tram.surface_height()
	var right := self._new_track("Tram %d right" % tram.num)
	var left := self._new_track("Tram %d left" % tram.num)
	var steps: int = maxi(1, ceili((to - from) / POINT_SPACING))
	for step: int in steps + 1:
		var offset: float = lerpf(from, to, float(step) / steps)
		var centre: Vector3 = curve.sample_baked(offset, true) + Vector3.UP * height
		var side: Vector3 = TramTrackShapes.right_of(curve, offset) * TRACK_OFFSET
		right.add_node(RailNodeData.of(step, centre + side, right))
		left.add_node(RailNodeData.of(step, centre - side, left))
	self._sides[tram.num] = [right, left]

## A new, empty running or U-turn track with the next free number.
func _new_track(track_name: String) -> RailTrackData:
	var track := RailTrackData.new()
	track.num = self.tracks.size()
	track.infr_domain = EnumInfrDomain.TRAM
	track.infr_type_key = GAUGE_KEY
	track.rail_head_height_override = RAIL_HEAD_HEIGHT
	track.line_name = track_name
	self.tracks[track.num] = track
	return track

## The running track end nodes at one tram track end: [right-hand, left-hand], or [] if the road got
## no running tracks.
func _end_nodes(end: TramTrackEnd) -> Array[RailNodeData]:
	var nodes: Array[RailNodeData] = []
	if self._sides.has(end.tram.num):
		for track: RailTrackData in self._sides[end.tram.num]:
			nodes.append(track.get_end_node() if end.at_last else track.get_rail_node(0))
	return nodes

## Whether the road at this end got running tracks (it may be too short for its U-turns and forks).
func _has_tracks(end: TramTrackEnd) -> bool:
	return self._sides.has(end.tram.num)

## The two node pairs that continue into each other at a joint, each pair moved onto one shared point
## so the joined curves meet exactly. The track arriving at the meeting on one road continues into the
## track leaving it on the other, in both directions; see _arriving() / _leaving().
##
## Not by distance: where two roads meet at a right angle and both start (or both end) there, a right
## track end is exactly as far from the other road's right end as from its left end, and picking by
## distance could join two leaving tracks, sending trams down the wrong side.
func _pair_joint(meeting: TramMeeting) -> Array[Array]:
	var pairs: Array[Array] = []
	var a: TramTrackEnd = meeting.ends[0]
	var b: TramTrackEnd = meeting.ends[1]
	if not self._has_tracks(a) or not self._has_tracks(b):
		return pairs # One road is too short for track: the other one just stops there.
	pairs.append([self._arriving(a), self._leaving(b)])
	pairs.append([self._arriving(b), self._leaving(a)])
	for pair: Array in pairs:
		var shared: Vector3 = (pair[0].position + pair[1].position) / 2.0
		pair[0].position = shared
		pair[1].position = shared
	return pairs

## A corner: both roads' running tracks stop corner_clearance() before the meeting, and a curved
## corner track (TramTrackShapes.bridge(), leaving and entering along the running tracks, so no kink)
## joins the track arriving on one road to the one leaving on the other, both ways. Each corner track
## is joined at both ends with a plain two-arm junction. Seen from above, a right-hand bend:
##
##        b |  ^ |                 The inner corner track (here the one arriving from b) turns
##          |  | |                 TRACK_OFFSET tighter than the road centreline, the outer one
##    ======'  | '                 TRACK_OFFSET wider; both start and end level with each other.
##   a  ======'
func _connect_corner(meeting: TramMeeting) -> void:
	var a: TramTrackEnd = meeting.ends[0]
	var b: TramTrackEnd = meeting.ends[1]
	if not self._has_tracks(a) or not self._has_tracks(b):
		return # One road is too short for track: the other one just stops there.
	var corner_name: String = "Tram corner %d/%d" % [a.tram.num, b.tram.num]
	for pair: Array in [[a, b], [b, a]]:
		var from: RailNodeData = self._arriving(pair[0])
		var to: RailNodeData = self._leaving(pair[1])
		var corner := self._bridge(from, to, "%s from %d" % [corner_name, pair[0].tram.num])
		self.corner_tracks.append(corner)
		self._join(from, corner.get_rail_node(0))
		self._join(corner.get_end_node(), to)

## The U-turn at one line end, along the endcap mesh's centreline (TramTrackShapes.uturn()). Its node
## order is its driving order: from the track arriving at the line end to the one leaving it.
func _add_uturn(end: TramTrackEnd) -> void:
	if not self._has_tracks(end):
		return
	var enter: RailNodeData = self._arriving(end)
	var leave: RailNodeData = self._leaving(end)
	var curve: Curve3D = end.tram.ensure_curve()
	# The same frame TramTrack3D places its endcap in: the line end, lifted to the road surface,
	# and the direction from there into the line.
	var line_end: Vector3 = curve.sample_baked(curve.get_baked_length() if end.at_last else 0.0, true) + Vector3.UP * end.tram.surface_height()
	var inward: Vector3 = InfrUtils.direction_into(curve, end.at_last)
	var points: Array[Vector3] = TramTrackShapes.uturn(enter.position, leave.position,
		line_end + inward * LOOP_CENTRE, inward, TRACK_OFFSET, ARC_STEPS)
	var uturn := self._track_through(points, "Tram %d U-turn at %s" % [end.tram.num, "end" if end.at_last else "start"])
	self._join(enter, uturn.get_rail_node(0))
	self._join(uturn.get_end_node(), leave)

## Connect a T fork; other forks (four or more road ends, or a road ending at another road's
## middle) are left open, trams stop there. Seen from above with trams keeping right:
##
##                    side road
##                   |  ^   |
##           turn in |  |   | turn out          Every running track stops FORK_CLEARANCE before
##         .--------'   |    '--------.         the meeting. Two through pieces carry the main
##   main a ===========================  main b road across, four connectors turn into and
##         <=========================          out of the side road.
##
## Naming: "main road" and "side road" are the roads of the T (see TramMeeting.t_parts()). Each of
## the six switches below has its own **static** arm (the running track, always connected) and two
## **movable** arms (the tracks it can be set to), as rail switches do (see _switch()).
##
## The six switches:
## - facing, where a main track arrives: static arm the arriving track, movable arms straight on (the
##   through piece, set by default) and the turn into the side road;
## - facing, where the side road's track arrives: movable arms the turns towards main a and main b;
## - trailing, where a main track leaves: static arm the leaving track, movable arms the through piece
##   and the turn out of the side road. Trams come in on a movable arm and always continue on the
##   static one, whatever the setting, so the player never sets these;
## - trailing, where the side road's track leaves: movable arms the turns in from main a and main b.
## Only the facing ones are listed in facing_switches and get a clickable post.
## Which running track arrives and which leaves follows from right-hand running alone, so roads
## drawn either way round need no special case.
func _connect_fork(meeting: TramMeeting) -> void:
	var parts: Dictionary = meeting.t_parts()
	if parts.is_empty():
		return
	var a: TramTrackEnd = parts.main[0]
	var b: TramTrackEnd = parts.main[1]
	var side: TramTrackEnd = parts.side
	for end: TramTrackEnd in [a, b, side]:
		if not self._has_tracks(end):
			return # A road too short for track: the fork cannot be built, trams stop here.
	var fork_name: String = "Tram fork %d/%d/%d" % [a.tram.num, b.tram.num, side.tram.num]
	var a_to_b := self._bridge(self._arriving(a), self._leaving(b), fork_name + " through")
	var b_to_a := self._bridge(self._arriving(b), self._leaving(a), fork_name + " through back")
	var a_in := self._bridge(self._arriving(a), self._leaving(side), fork_name + " turn in from %d" % a.tram.num)
	var b_in := self._bridge(self._arriving(b), self._leaving(side), fork_name + " turn in from %d" % b.tram.num)
	var out_a := self._bridge(self._arriving(side), self._leaving(a), fork_name + " turn out to %d" % a.tram.num)
	var out_b := self._bridge(self._arriving(side), self._leaving(b), fork_name + " turn out to %d" % b.tram.num)
	self.fork_tracks.append_array([a_to_b, b_to_a, a_in, b_in, out_a, out_b])
	# Facing switches: trams arrive on the static arm and the setting chooses the movable arm. On the
	# main road the through piece comes first, so straight on is the default setting.
	self.facing_switches.append(self._switch(self._arriving(a), [a_to_b.get_rail_node(0), a_in.get_rail_node(0)]))
	self.facing_switches.append(self._switch(self._arriving(b), [b_to_a.get_rail_node(0), b_in.get_rail_node(0)]))
	self.facing_switches.append(self._switch(self._arriving(side), [out_a.get_rail_node(0), out_b.get_rail_node(0)]))
	# Trailing switches: trams arrive on a movable arm and always continue on the static one.
	self._switch(self._leaving(b), [a_to_b.get_end_node(), out_b.get_end_node()])
	self._switch(self._leaving(a), [b_to_a.get_end_node(), out_a.get_end_node()])
	self._switch(self._leaving(side), [a_in.get_end_node(), b_in.get_end_node()])

## The running track end where trams arrive at a meeting: at a road's last node that is the
## right-hand track (driven in node order), at its first node the left-hand one.
func _arriving(end: TramTrackEnd) -> RailNodeData:
	var nodes: Array[RailNodeData] = self._end_nodes(end)
	return nodes[0] if end.at_last else nodes[1]

## The running track end where trams leave a meeting, the other side of _arriving().
func _leaving(end: TramTrackEnd) -> RailNodeData:
	var nodes: Array[RailNodeData] = self._end_nodes(end)
	return nodes[1] if end.at_last else nodes[0]

## A new track from one running track end to another, driven in node order, along
## TramTrackShapes.bridge(): it leaves `from` the way its track ran and enters `to` the way its track
## runs on. Its end points are exactly the two nodes' positions, so the switch arms share them.
func _bridge(from: RailNodeData, to: RailNodeData, track_name: String) -> RailTrackData:
	var points: Array[Vector3] = TramTrackShapes.bridge(from.position, TramTrackShapes.outward(from),
		to.position, TramTrackShapes.outward(to), CONNECTOR_SPACING)
	return self._track_through(points, track_name)

## A new track through `points`, in that order, with its curve built.
func _track_through(points: Array[Vector3], track_name: String) -> RailTrackData:
	var track := self._new_track(track_name)
	for pos: Vector3 in points:
		track.add_node(RailNodeData.of(track.nodes.size(), pos, track))
	track.build_curve()
	return track

## A switch, as rail switches are. Naming at the level of one switch (the same as rail data, where an
## arm's "static": true / RailJunctionArm.static_track marks it):
## - the **static** arm is always connected: the single track on one side of the switch;
## - the **movable** arms are the tracks on the other side; the setting connects one of them.
## A tram arriving on the static arm goes on along the movable arm that is set; arriving on a movable
## arm it always continues on the static one. The first movable arm is the initial setting.
## (Older rail code calls the static arm "root" and the set movable arm "connected", see
## CurrentJunctionSetting.)
func _switch(static_end: RailNodeData, movable_ends: Array[RailNodeData]) -> RailJunctionData:
	return self._add_junction(static_end, movable_ends, false)

## A plain joint of two track ends, the same way rail tracks meet: a two-arm junction whose arms are
## both static, so it always connects them (RailJunctionSetting makes a two-track junction a fixed
## connection).
func _join(a: RailNodeData, b: RailNodeData) -> void:
	self._add_junction(a, [b], true)

## A junction at `static_end`'s position joining it to `others`. The arm at `static_end` is always
## static; the others are static too for a plain joint (`all_static`), movable for a switch.
func _add_junction(static_end: RailNodeData, others: Array[RailNodeData], all_static: bool) -> RailJunctionData:
	var junction := RailJunctionData.new(static_end.position)
	var nodes: Array[RailNodeData] = [static_end]
	nodes.append_array(others)
	for node: RailNodeData in nodes:
		var arm := RailJunctionArm.new()
		arm.static_track = all_static or node == static_end
		arm.railNode = node
		node.fork = arm
		junction.connect_rail_node_fork(arm)
	junction.refresh_setting()
	self.junctions.append(junction)
	return junction
#endregion

## Junctions, arms and nodes reference each other (junction ↔ arm, arm ↔ node). Break the cycles
## when the network goes away, or none of it is ever freed.
func release() -> void:
	for junction: RailJunctionData in self.junctions:
		junction.release_legs()
		junction.fork3d = null
	for track: RailTrackData in self.tracks.values():
		for node: RailNodeData in track.nodes:
			if node.fork != null:
				node.fork.railNode = null
				node.fork = null
		track.nodes.clear()
	self.junctions.clear()
	self.facing_switches.clear()
	self.fork_tracks.clear()
	self.corner_tracks.clear()
	self._by_road.clear()
	self._graph = null
	self.tracks.clear()
	self._sides.clear()
	self.meetings.clear()
