## Places and removes rail waypoints (RailMarkerData, train routing step 2b) and shows each as a
## railway waypoint sign beside its track. Session-scoped like rail signals: the markers live in
## RailsLoader.markers, the authored track geometry is untouched.
class_name RailMarkerTool extends Node

const MARKER_SCENE: String = "res://assets/meshes/markers/railway_waypoint/railway_waypoint.tscn"
## The player must stand within this horizontal distance of the track centreline.
const MAX_PLACEMENT_DISTANCE: float = 4.0
## Removal picks the nearest marker within this distance of the player.
const MAX_REMOVAL_DISTANCE: float = 6.0
## How far beside the centreline the sign stands, clear of passing trains (like the signal labels).
const SIGN_SIDE_OFFSET: float = 2.5
## The name label floats just above the 2.64 m sign.
const LABEL_HEIGHT: float = 3.0

var rails: RailsLoader
## {marker num: Node3D}
var _views: Dictionary = {}
var _message: Label

## Shared entry point for the build picker; the location is captured before the dialog opens.
func open_placement_dialog() -> bool:
	var player: BasicFpsPlayer = _walking_player()
	if player == null:
		return false
	var placement: Dictionary = placement_at(player.global_position)
	if placement.is_empty():
		_show_message("Stand on a rail track to place a marker.")
		return false
	var script: GDScript = load("res://game/gamescripts/ui/dialogs/rail_marker/rail_marker_dialog.gd")
	get_tree().root.add_child(script.create(self, placement))
	return true

## The nearest track within reach, and the side of it the player stands on: the sign goes there unless
## the dialog says otherwise. Sides are seen along the track's node order, as RailMarkerData stores them.
func placement_at(position: Vector3) -> Dictionary:
	var spot: Dictionary = RailTrackPick.nearest(rails, position, MAX_PLACEMENT_DISTANCE)
	if spot.is_empty():
		return {}
	var right: Vector3 = spot.tangent.cross(Vector3.UP)
	var offset_to_player: Vector3 = position - spot.point
	var side: RailMarkerData.SignSide = RailMarkerData.SignSide.RIGHT
	if offset_to_player.dot(right) < 0.0:
		side = RailMarkerData.SignSide.LEFT
	return {"track_num": spot.track.num, "offset": spot.offset, "side": side}

## Store a marker at the captured location and show its sign. Null when the track has changed meanwhile.
func place(placement: Dictionary, title: String, side: RailMarkerData.SignSide) -> RailMarkerData:
	# The track may have been erased while the dialog was open.
	var track: RailTrackData = rails.track_storage.find(placement.track_num)
	if track == null or track.curve == null or placement.offset < 0.0 or placement.offset > track.curve.get_baked_length():
		return null
	var num: int = rails.markers.next_num()
	var marker_name: String = title.strip_edges()
	if marker_name.is_empty():
		marker_name = "Marker %d" % num
	var marker: RailMarkerData = RailMarkerData.of(num, marker_name, track.num, placement.offset, side)
	rails.markers.add(marker)
	_show_marker(marker, track)
	return marker

#region Removal
## The radial menu offers removal only while a marker is within reach of the walking player.
func can_remove_near_player() -> bool:
	var player: BasicFpsPlayer = _walking_player()
	return player != null and nearest_marker(player.global_position) != null

## Remove the marker nearest to the walking player, from the radial menu.
func remove_near_player() -> bool:
	var player: BasicFpsPlayer = _walking_player()
	if player == null:
		return false
	var marker: RailMarkerData = nearest_marker(player.global_position)
	if marker == null:
		_show_message("Stand next to a rail marker to remove it.")
		return false
	var title: String = marker.display_name()
	if not remove(marker):
		return false
	_show_message("Removed %s." % title)
	return true

## The nearest marker to a world position, measured to its point on the track centreline.
func nearest_marker(position: Vector3, max_distance: float = MAX_REMOVAL_DISTANCE) -> RailMarkerData:
	var best: RailMarkerData = null
	var best_distance: float = max_distance
	for marker: RailMarkerData in rails.markers.markers:
		var track: RailTrackData = rails.track_storage.find(marker.track_num)
		if track == null or track.curve == null:
			continue
		var distance: float = RailTrackPick.to_world(rails, track, track.curve.sample_baked(marker.offset)).distance_to(position)
		if distance <= best_distance:
			best_distance = distance
			best = marker
	return best

## Drop the marker and its sign. Routes naming it are not touched here (markers as route points: 2c).
func remove(marker: RailMarkerData) -> bool:
	if not rails.markers.remove(marker):
		return false
	var view: Node = _views.get(marker.num)
	_views.erase(marker.num)
	if is_instance_valid(view):
		# Detach now; queued deletion alone leaves the sign visible until the frame ends.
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

## The sign beside the track on the marker's side, with its name above it. A root node at the centreline
## point carries both, so removal drops one node.
func _show_marker(marker: RailMarkerData, track: RailTrackData) -> void:
	var root := Node3D.new()
	root.name = "RailMarker_%d" % marker.num
	add_child(root)
	root.global_position = RailTrackPick.to_world(rails, track, track.curve.sample_baked(marker.offset))
	var increasing: Vector3 = RailTrackPick.tangent(rails, track, marker.offset)
	# +1 right of the node order, -1 left of it.
	var side: float = 1.0 if marker.side == RailMarkerData.SignSide.RIGHT else -1.0
	var offset: Vector3 = increasing.cross(Vector3.UP).normalized() * SIGN_SIDE_OFFSET * side
	# Set the post on the ground beside the track instead of floating at rail height.
	var position: Vector3 = root.global_position + offset
	var query := PhysicsRayQueryParameters3D.create(position + Vector3.UP * 3.0, position - Vector3.UP * 10.0, CollisionLayers.WORLD)
	var ground: Dictionary = root.get_world_3d().direct_space_state.intersect_ray(query)
	if not ground.is_empty():
		offset.y = ground.position.y - root.global_position.y
	var post: Node3D = (load(MARKER_SCENE) as PackedScene).instantiate()
	post.position = offset
	_set_render_layers(post)
	root.add_child(post)
	# Right-hand running: a sign right of the node order faces trains travelling in node order, a left
	# one those travelling against it. Kept level, so gradients don't tilt the post. The model's front
	# is +Z (like the rail signal's), hence use_model_front: plain look_at() turns -Z to the target.
	var facing: Vector3 = increasing * -side
	if not facing.is_zero_approx():
		post.look_at(post.global_position + facing, Vector3.UP, true)
	var label := Label3D.new()
	label.text = marker.display_name()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 48
	label.outline_size = 12
	label.pixel_size = 0.015
	label.modulate = Color("ffe09a")
	label.position = offset + Vector3.UP * LABEL_HEIGHT
	root.add_child(label)
	_views[marker.num] = root

## The sign is infrastructure for the cameras' culling masks, like road markers and tracks.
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
