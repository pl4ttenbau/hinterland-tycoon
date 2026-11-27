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
##     track on the same side. Geometry picks the partner, so a road drawn the other way round still
##     keeps trams on the right.
##   - FORK: more roads meet, or a road ends at another road's middle. Left open for now: a tram
##     stops there. Tram forks (plan step 4d) connect these, see _connect_fork().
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
## All junctions, joints and (later) switches.
var junctions: Array[RailJunctionData] = []
## Where tram track ends meet, and how they are connected there.
var meetings: Array[TramMeeting] = []
## Tram track num -> [right-hand running track, left-hand running track].
var _sides: Dictionary[int, Array] = {}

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

## Whether one end of a tram track is a line end, where TramTrack3D shows a U-turn endcap.
func is_capped(tram_track_num: int, at_last: bool) -> bool:
	var meeting: TramMeeting = self.meeting_at(tram_track_num, at_last)
	return meeting != null and meeting.kind() == TramMeeting.Kind.LINE_END
#endregion

#region Building
## Build the whole network. The order matters:
## 1. meetings first: whether an end is a line end decides where its running tracks stop;
## 2. running tracks, as nodes only;
## 3. joints move the meeting node pairs onto one point, so they come before any curve is built;
## 4. curves, then the junctions of the joints;
## 5. U-turns, which need the finished running track ends;
## 6. forks (not yet, see _connect_fork()).
static func build(tram_tracks: Array[TramTrackData]) -> TramTrackNetwork:
	var network := TramTrackNetwork.new()
	network.meetings = TramTrackNetwork.find_meetings(tram_tracks)
	for track: TramTrackData in tram_tracks:
		network._add_running_tracks(track, network.is_capped(track.num, false), network.is_capped(track.num, true))
	var joint_pairs: Array[Array] = []
	for meeting: TramMeeting in network.meetings:
		if meeting.kind() == TramMeeting.Kind.JOINT:
			joint_pairs.append_array(network._pair_joint(meeting))
	for track: RailTrackData in network.tracks.values():
		track.build_curve()
	for pair: Array in joint_pairs:
		network._join(pair[0], pair[1])
	for meeting: TramMeeting in network.meetings:
		match meeting.kind():
			TramMeeting.Kind.LINE_END:
				network._add_uturn(meeting.ends[0].tram, meeting.ends[0].at_last)
			TramMeeting.Kind.FORK:
				network._connect_fork(meeting)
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
## TRACK_OFFSET to each side. At a line end they stop ENDCAP_LENGTH early; the U-turn covers the rest.
func _add_running_tracks(tram: TramTrackData, cap_start: bool, cap_end: bool) -> void:
	var curve: Curve3D = tram.ensure_curve()
	var from: float = ENDCAP_LENGTH if cap_start else 0.0
	var to: float = curve.get_baked_length() - (ENDCAP_LENGTH if cap_end else 0.0)
	if to - from < MIN_TRACK_LENGTH:
		push_warning("Tram track %d is too short for its U-turns; trams cannot run on it" % tram.num)
		return
	var height: float = tram.surface_height()
	var right := self._new_track("Tram %d right" % tram.num)
	var left := self._new_track("Tram %d left" % tram.num)
	var steps: int = maxi(1, ceili((to - from) / POINT_SPACING))
	for step: int in steps + 1:
		var offset: float = lerpf(from, to, float(step) / steps)
		var centre: Vector3 = curve.sample_baked(offset, true) + Vector3.UP * height
		var side: Vector3 = TramTrackNetwork.right_of(curve, offset) * TRACK_OFFSET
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

## Horizontal unit vector to the right of the curve's direction at `offset`. Measured over a metre,
## so a single odd curve point cannot flip it.
static func right_of(curve: Curve3D, offset: float) -> Vector3:
	var length: float = curve.get_baked_length()
	var ahead: Vector3 = curve.sample_baked(minf(offset + 0.5, length), true) - curve.sample_baked(maxf(offset - 0.5, 0.0), true)
	ahead.y = 0.0
	if ahead.is_zero_approx():
		return Vector3.RIGHT
	# Facing along `ahead` with +Y up, the right-hand side is ahead × up.
	return ahead.normalized().cross(Vector3.UP).normalized()

## The running track end nodes of one tram track end: [right-hand, left-hand], or [] if the road got
## no running tracks.
func _end_nodes(tram_track_num: int, at_last: bool) -> Array[RailNodeData]:
	var nodes: Array[RailNodeData] = []
	if self._sides.has(tram_track_num):
		for track: RailTrackData in self._sides[tram_track_num]:
			nodes.append(track.get_end_node() if at_last else track.get_rail_node(0))
	return nodes

## The two node pairs that continue into each other at a joint, each pair moved onto one shared point
## so the joined curves meet exactly. Each running track end of the first road continues into the
## nearer running track end of the second. That is always the same side of the street: where both
## roads run the same way it is right into right, where the second road is drawn the other way round
## it is right into left (whose driving direction is then the same).
func _pair_joint(meeting: TramMeeting) -> Array[Array]:
	var pairs: Array[Array] = []
	var a: Array[RailNodeData] = self._end_nodes(meeting.ends[0].tram.num, meeting.ends[0].at_last)
	var b: Array[RailNodeData] = self._end_nodes(meeting.ends[1].tram.num, meeting.ends[1].at_last)
	if a.is_empty() or b.is_empty():
		return pairs # One road is too short for track: the other one just stops there.
	var crossed: bool = a[0].position.distance_to(b[1].position) < a[0].position.distance_to(b[0].position)
	pairs.append([a[0], b[1] if crossed else b[0]])
	pairs.append([a[1], b[0] if crossed else b[1]])
	for pair: Array in pairs:
		var shared: Vector3 = (pair[0].position + pair[1].position) / 2.0
		pair[0].position = shared
		pair[1].position = shared
	return pairs

## The U-turn at one line end, along the endcap mesh's centreline: from the end of one running track
## straight on to the loop, a semicircle around the road centre, and straight back to the other
## running track. The U-turn's node order is its driving order: at the road's last node trams arrive
## on the right-hand track and leave on the left-hand one; at the first node it is the other way round.
func _add_uturn(tram: TramTrackData, at_last: bool) -> void:
	var ends: Array[RailNodeData] = self._end_nodes(tram.num, at_last)
	if ends.is_empty():
		return
	var enter: RailNodeData = ends[0] if at_last else ends[1]
	var leave: RailNodeData = ends[1] if at_last else ends[0]
	var curve: Curve3D = tram.ensure_curve()
	var length: float = curve.get_baked_length()
	var at: float = length if at_last else 0.0
	# The same frame TramTrack3D places its endcap in: the line end, lifted to the road surface,
	# and the direction from there into the line.
	var end: Vector3 = curve.sample_baked(at, true) + Vector3.UP * tram.surface_height()
	var inward: Vector3 = curve.sample_baked(clampf(at + (-1.0 if at_last else 1.0), 0.0, length), true) - curve.sample_baked(at, true)
	inward = inward.normalized() if not inward.is_zero_approx() else Vector3.FORWARD
	var centre: Vector3 = end + inward * LOOP_CENTRE
	# Unit vector from the road centre towards the side the U-turn starts on.
	var across: Vector3 = enter.position - end
	across = (across - inward * across.dot(inward)).normalized()
	# The arc goes from `across` round the far side of the centre (away from the line) to `-across`.
	var points: Array[Vector3] = [enter.position]
	for step: int in ARC_STEPS + 1:
		var angle: float = PI * step / ARC_STEPS
		points.append(centre + across * TRACK_OFFSET * cos(angle) - inward * TRACK_OFFSET * sin(angle))
	points.append(leave.position)
	var uturn := self._new_track("Tram %d U-turn at %s" % [tram.num, "end" if at_last else "start"])
	for pos: Vector3 in points:
		uturn.add_node(RailNodeData.of(uturn.nodes.size(), pos, uturn))
	uturn.build_curve()
	self._join(enter, uturn.get_rail_node(0))
	self._join(uturn.get_end_node(), leave)

## Where three or more tram roads meet, or one ends at another's middle. Not connected yet: trams
## stop at such an end. Plan step 4d connects them with switches, as rails do:
## - each running track end that arrives here gets short connector tracks to the running tracks it
##   may continue on (turning right, going straight, turning left), on the same side of the street;
## - a road passing through (meeting.through) has to be split there first, so its running tracks
##   end and start at the meeting like the others;
## - the connectors and the running track ends meet in RailJunctionData with three or more arms, whose
##   settings then work like rail switches (and signal blocks can protect them).
func _connect_fork(_meeting: TramMeeting) -> void:
	pass

## A plain joint of two track ends, the same way rail tracks meet: a two-arm junction that always
## connects them (RailJunctionSetting makes a two-track junction a fixed connection).
func _join(a: RailNodeData, b: RailNodeData) -> void:
	var junction := RailJunctionData.new(a.position)
	for node: RailNodeData in [a, b]:
		var arm := RailJunctionArm.new()
		arm.static_track = true
		arm.railNode = node
		node.fork = arm
		junction.connect_rail_node_fork(arm)
	junction.refresh_setting()
	self.junctions.append(junction)
#endregion

## Junctions, arms and nodes reference each other (junction ↔ arm, arm ↔ node). Break the cycles
## when the network goes away, or none of it is ever freed.
func release() -> void:
	for junction: RailJunctionData in self.junctions:
		junction.release_legs()
	for track: RailTrackData in self.tracks.values():
		for node: RailNodeData in track.nodes:
			if node.fork != null:
				node.fork.railNode = null
				node.fork = null
		track.nodes.clear()
	self.junctions.clear()
	self.tracks.clear()
	self._sides.clear()
	self.meetings.clear()
