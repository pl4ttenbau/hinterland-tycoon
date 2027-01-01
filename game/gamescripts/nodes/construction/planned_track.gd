## A rail track the player is drawing, see PlannedLine. It starts at a junction (ConnectTracksTool picks the nearest), takes over
## the gauge of the track it continues and leaves the junction in that track's direction.
@icon("res://assets/icons/nodes_3d/icon_deco.svg")
class_name PlannedTrack extends PlannedLine

const MARKER_SCENE = "res://assets/meshes/markers/infr_end/selected_node.tscn"
## A track runs this far above the ground, on its bed of ballast.
const BEDDING_OFFSET := Vector3(0, 0.2, 0)

var _fork: RailJunctionData
## The end of the track this one continues.
var _approach: RailNodeData


## A plan for a track from `fork`, or null if nothing can be connected there.
static func at(fork: RailJunctionData) -> PlannedTrack:
	var approach: RailNodeData = _get_approach(fork)
	if approach == null:
		return null
	var plan := PlannedTrack.new()
	plan._fork = fork
	plan._approach = approach
	return plan


func _ready() -> void:
	super()
	# Shows which junction the track will start at. It goes away with the plan.
	if is_instance_valid(_fork.fork3d):
		var marker: Node3D = load(MARKER_SCENE).instantiate()
		add_child(marker)
		marker.global_transform = _fork.fork3d.global_transform


#region Drawing
func _point_for(clicked: Vector3) -> Vector3:
	return clicked + BEDDING_OFFSET


func _begin(_clicked: Vector3) -> AbstractInfrLine:
	var track := RailTrackData.new()
	track.infr_type_key = _approach.parent_line.infr_type_key
	track.start_tangent = (_approach.parent_line as RailTrackData).get_tangent_into_endpoint(_approach)
	track.add_node(RailNodeData.of(0, _fork.pos, track), false)
	return track


func _new_node(index: int, point: Vector3) -> AbstractInfrNode:
	return RailNodeData.of(index, point, line as RailTrackData)


func _make_preview() -> InfrLine3D:
	var track := line as RailTrackData
	var view: RailTrack3D = track.get_rail_type().scene.instantiate()
	view.is_construction_preview = true
	view.track = track
	view.name = "RailConstructionPreview"
	return view
#endregion


#region Price and texts
func price() -> int:
	return segment_count() * CompanyData.TRACK_SEGMENT_COST


func caption() -> String:
	if segment_count() == 0:
		return "New track · %s per segment" % DecimalStringHelper.money(CompanyData.TRACK_SEGMENT_COST)
	return "Track, %d mm · %s m · %s" % [(line as RailTrackData).get_gauge_mm(), DecimalStringHelper.fixed(length(), 1),
		DecimalStringHelper.money(price())]
#endregion


#region Building
func build() -> String:
	if segment_count() == 0:
		return "There is no track to build."
	# The network may have changed while the player was looking around.
	if _get_approach(_fork) != _approach or _approach.parent_line.infr_type_key != line.infr_type_key:
		return "The rail connection changed. Start a new plan from the junction."
	var company := CompanyData.current()
	if company != null and not company.spend(price()):
		return company.spending_error(price())
	# The very same curve goes from the preview to the finished track. From here on it is no longer this plan's.
	var track := line as RailTrackData
	line = null
	_register(track)
	return ""


func _register(track: RailTrackData) -> void:
	var rails: RailsLoader = Managers.rails
	track.num = rails.track_storage.next_num()
	track.line_name = "New Track %d" % track.num
	var connection := RailJunctionArm.new()
	connection.railNode = track.nodes[0]
	track.nodes[0].fork = connection

	rails.fork_storage.add(connection)
	# The line_added listener attaches the endpoint to the selected fork.
	rails.track_storage.add(track)
	var view: RailTrack3D = rails.spawn_rail_track(track)
	_fork.refresh_setting()

	var world: WorldMapScene = Managers.map_spawner.terrain_container
	var bed: PathMesh3D = view.get_bed_mesh()
	if is_instance_valid(world) and bed != null and bed.mesh != null:
		var bounds: AABB = bed.mesh.get_aabb()
		world.clear_rail_vegetation(track.curve, maxf(absf(bounds.position.x), absf(bounds.end.x)))
	Loggie.info("Created connected track: %s" % track.line_name)


## The track end a new track at `fork` continues, or null if the fork is gone or has none.
static func _get_approach(fork: RailJunctionData) -> RailNodeData:
	if fork == null or Managers.forks.get_fork_at_pos(fork.pos) != fork or fork.connected_tracks.is_empty():
		return null
	var approach_num: int = fork.get_static_track_num()
	for connection: RailJunctionArm in fork.node_forks:
		var node: RailNodeData = connection.railNode
		if connection.track.num == approach_num and (node.is_first() or node.is_last()):
			return node
	return null
#endregion
