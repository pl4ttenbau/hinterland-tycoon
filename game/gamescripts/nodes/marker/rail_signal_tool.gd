## Places block signals beside rail tracks and drives their lamps from block occupancy.
class_name RailSignalTool extends Node

## The player must stand within this horizontal distance of the track centreline.
const MAX_PLACEMENT_DISTANCE: float = 4.0
## Removal picks the nearest signal within this distance of the player.
const MAX_REMOVAL_DISTANCE: float = 6.0
const SIGNAL_SCENE: PackedScene = preload("res://assets/meshes/infr/rail/soviet_signal/soviet_signal.tscn")
const SIGNAL_VISUAL = preload("res://assets/meshes/infr/rail/soviet_signal/soviet_signal.gd")
## Masts stand on the right-hand side of the direction they apply to.
const SIGNAL_SIDE_OFFSET: float = 2.5
const LABEL_HEIGHT: float = 7.2
const REFRESH_SECONDS: float = 0.25

var rails: RailsLoader
## {signal num: {direction: signal visual}}
var _signals: Dictionary = {}
var _views: Dictionary = {}
var _message: Label
var _since_refresh: float = 0.0

## Shared entry point for the circular menu; the location is captured before the dialog opens.
func open_placement_dialog() -> bool:
	if Managers.rails != rails or UiState.current_diag != null or not is_instance_valid(GlobalState.player):
		return false
	if GlobalState.player.control.is_in_vehicle():
		return false
	var player: BasicFpsPlayer = GlobalState.player.walking_body
	if not is_instance_valid(player):
		return false
	var camera: Camera3D = get_viewport().get_camera_3d()
	var forward: Vector3 = -camera.global_basis.z if camera != null else -player.global_basis.z
	var placement: Dictionary = placement_at(player.global_position, forward)
	if placement.is_empty():
		_show_message("Stand on a rail track to place a signal.")
		return false
	var script: GDScript = load("res://game/gamescripts/ui/dialogs/rail_signal/rail_signal_dialog.gd")
	get_tree().root.add_child(script.create(self, placement))
	return true

## The nearest track within reach. The default facing is the player's view direction along the track.
func placement_at(position: Vector3, forward: Vector3) -> Dictionary:
	var spot: Dictionary = RailTrackPick.nearest(rails, position, MAX_PLACEMENT_DISTANCE)
	if spot.is_empty():
		return {}
	var facing: RailSignalData.Facing = RailSignalData.Facing.NODES_INCREASE
	if forward.dot(spot.tangent) < 0.0:
		facing = RailSignalData.Facing.NODES_DECREASE
	return {"track_num": spot.track.num, "offset": spot.offset, "facing": facing}

## Store a signal at the captured location and show its masts.
func place(placement: Dictionary, title: String, facing: RailSignalData.Facing) -> RailSignalData:
	## The track may have been erased while the dialog was open.
	var track: RailTrackData = rails.track_storage.find(placement.track_num)
	if track == null or track.curve == null or placement.offset < 0.0 or placement.offset > track.curve.get_baked_length():
		return null
	var rail_signal := RailSignalData.new()
	rail_signal.num = rails.signals.next_num()
	rail_signal.signal_name = title.strip_edges()
	if rail_signal.signal_name.is_empty():
		rail_signal.signal_name = "Signal %d" % rail_signal.num
	rail_signal.track_num = track.num
	rail_signal.offset = placement.offset
	rail_signal.facing = facing
	rails.signals.add(rail_signal)
	_show_signal(rail_signal, track)
	refresh_aspects()
	return rail_signal

#region Removal
## The circular menu offers removal only while a signal is within reach of the walking player.
func can_remove_near_player() -> bool:
	var player: BasicFpsPlayer = _walking_player()
	return player != null and nearest_signal(player.global_position) != null

## Remove the signal nearest to the walking player, from the circular menu.
func remove_near_player() -> bool:
	var player: BasicFpsPlayer = _walking_player()
	if player == null:
		return false
	var rail_signal: RailSignalData = nearest_signal(player.global_position)
	if rail_signal == null:
		_show_message("Stand next to a rail signal to remove it.")
		return false
	var title: String = rail_signal.signal_name
	if not remove(rail_signal):
		return false
	_show_message("Removed %s." % title)
	return true

## The nearest signal to a world position, measured to its point on the track centreline.
func nearest_signal(position: Vector3, max_distance: float = MAX_REMOVAL_DISTANCE) -> RailSignalData:
	var best: RailSignalData = null
	var best_distance: float = max_distance
	for rail_signal: RailSignalData in rails.signals.signals:
		var track: RailTrackData = rails.track_storage.find(rail_signal.track_num)
		if track == null or track.curve == null:
			continue
		var distance: float = RailTrackPick.to_world(rails, track, track.curve.sample_baked(rail_signal.offset)).distance_to(position)
		if distance <= best_distance:
			best_distance = distance
			best = rail_signal
	return best

## Drop the signal and its masts. Trains and other signals see the change on their next check.
func remove(rail_signal: RailSignalData) -> bool:
	if not rails.signals.remove(rail_signal):
		return false
	_signals.erase(rail_signal.num)
	var view: Node = _views.get(rail_signal.num)
	_views.erase(rail_signal.num)
	if is_instance_valid(view):
		## Detach now; queued deletion alone leaves the mast visible until the frame ends.
		remove_child(view)
		view.queue_free()
	return true

func _walking_player() -> BasicFpsPlayer:
	if Managers.rails != rails or UiState.current_diag != null or not is_instance_valid(GlobalState.player):
		return null
	if GlobalState.player.control.is_in_vehicle():
		return null
	var player: BasicFpsPlayer = GlobalState.player.walking_body
	return player if is_instance_valid(player) else null
#endregion

func _process(delta: float) -> void:
	if _signals.is_empty():
		return
	_since_refresh += delta
	if _since_refresh < REFRESH_SECONDS:
		return
	_since_refresh = 0.0
	refresh_aspects()

## Recompute every signal's aspect from the current train positions and switch settings.
func refresh_aspects() -> void:
	var spans: Dictionary = RailSignalBlocks.occupancy(GlobalState.trains)
	for num: int in _signals:
		var rail_signal: RailSignalData = rails.signals.get_by_num(num)
		if rail_signal == null:
			continue
		for direction: Enums.PathDirection in _signals[num]:
			var clear: bool = RailSignalBlocks.is_block_clear(rail_signal, direction, rails.signals, spans)
			var visual: SIGNAL_VISUAL = _signals[num][direction]
			visual.set_lamps(0.0 if clear else 1.0, 0.0, 1.0 if clear else 0.0)

## One upright mast per protected direction, facing approaching trains on their right.
func _show_signal(rail_signal: RailSignalData, track: RailTrackData) -> void:
	var root := Node3D.new()
	root.name = "RailSignal_%d" % rail_signal.num
	add_child(root)
	var center: Vector3 = RailTrackPick.to_world(rails, track, track.curve.sample_baked(rail_signal.offset))
	var increasing: Vector3 = RailTrackPick.tangent(rails, track, rail_signal.offset)
	root.global_position = center
	_signals[rail_signal.num] = {}
	for direction: Enums.PathDirection in rail_signal.get_directions():
		var travel: Vector3 = increasing if direction == Enums.PathDirection.TRACK_NODES_INCREASE else -increasing
		var right: Vector3 = travel.cross(Vector3.UP).normalized()
		var offset: Vector3 = right * SIGNAL_SIDE_OFFSET
		# Match waypoint placement: put the ground-centred pivot on terrain beside the rails.
		var position: Vector3 = root.global_position + offset
		var query := PhysicsRayQueryParameters3D.create(position + Vector3.UP * 3.0, position - Vector3.UP * 10.0, CollisionLayers.WORLD)
		var ground: Dictionary = root.get_world_3d().direct_space_state.intersect_ray(query)
		if not ground.is_empty():
			offset.y = ground.position.y - root.global_position.y
		var visual: SIGNAL_VISUAL = SIGNAL_SCENE.instantiate()
		visual.name = "Increasing" if direction == Enums.PathDirection.TRACK_NODES_INCREASE else "Decreasing"
		visual.position = offset
		_set_render_layers(visual)
		root.add_child(visual)
		# The imported model faces +Z. Keep the mast upright even on a gradient.
		if not travel.is_zero_approx():
			visual.look_at(visual.global_position - travel, Vector3.UP, true)
		_signals[rail_signal.num][direction] = visual
		# Retain the user-supplied signal name without the former GO/STOP placeholder.
		var label := Label3D.new()
		label.text = rail_signal.signal_name
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 32
		label.outline_size = 8
		label.pixel_size = 0.012
		label.position = offset + Vector3.UP * LABEL_HEIGHT
		label.layers = RenderLayers.INFRS
		root.add_child(label)
	_views[rail_signal.num] = root

## Infrastructure cameras must see every mesh in the imported scene.
static func _set_render_layers(node: Node) -> void:
	if node is GeometryInstance3D:
		node.layers = RenderLayers.INFRS
	for child: Node in node.get_children():
		_set_render_layers(child)

func _show_message(text: String) -> void:
	if not is_instance_valid(_message):
		var canvas := CanvasLayer.new()
		add_child(canvas)
		_message = Label.new()
		_message.position = Vector2(24, 80)
		canvas.add_child(_message)
	_message.text = text
	_message.show()
	get_tree().create_timer(3.0).timeout.connect(func():
		if is_instance_valid(_message): _message.hide())
