## The round map in the corner of the HUD: the land around the player like on a printed map. It turns with the player,
## so what lies ahead is always at the top, and it shows more of the world the faster the player travels.
##
## This class only brings the parts together, once per frame:
##   MinimapView    which piece of the world is shown, and where a place in the world lies on the map
##   MinimapZoom    how large that piece is, by the player's speed
##   MinimapGround  draws the land
##   MinimapLines   draws roads and tracks, and the way ahead of the player's vehicle
##   MinimapIcons   draws stations, towns, industries and depots (MinimapPlaces finds them)
##   MinimapVehicles draws the player's other vehicles
##   MinimapLabels  writes the names of towns and vehicles
##   MinimapRim     draws the rim with N, E, S and W
## All drawing parts get the same view, so they always fit together. doc/minimap.md has the overview.
class_name Minimap extends Control

var view := MinimapView.new()
var zoom := MinimapZoom.new()

@onready var _ground: MinimapGround = %Ground
@onready var _lines: MinimapLines = %Lines
@onready var _icons: MinimapIcons = %Icons
@onready var _vehicles: MinimapVehicles = %Vehicles
@onready var _labels: MinimapLabels = %Labels
@onready var _rim: MinimapRim = %Rim
@onready var _player: TextureRect = $Player


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	# This control lives in the main viewport, so this is the player's camera, walking or in a vehicle. There is none for a
	# moment while a map loads.
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null or not _ground.follow_world(GlobalState.world_container):
		return
	var vehicle: Node3D = player_vehicle()
	zoom.follow(MinimapZoom.speed_kmh_of(vehicle), delta)
	_lines.follow(vehicle)
	_vehicles.follow(vehicle)
	view.metres_across = zoom.metres_across
	view.look_from(camera)
	refresh()


## The key works whether the map is shown or not, but not behind an open window or while the whole HUD is hidden, where
## nobody would see what it does.
func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"toggle_minimap") or event.is_echo():
		return
	if UiState.in_main_menu or UiState.current_diag != null or UiState.cinematic_mode:
		return
	visible = not visible
	get_viewport().set_input_as_handled()


## The vehicle the player sits in, driving or riding along; null on foot.
static func player_vehicle() -> Node3D:
	var player := GlobalState.player
	if not is_instance_valid(player) or player.control == null:
		return null
	return player.control.current_route_vehicle()


## Draw everything as `view` says.
func refresh() -> void:
	view.pixels_across = _ground.size.x
	_ground.show_view(view)
	_lines.show_view(view)
	_icons.show_view(view)
	_vehicles.show_view(view)
	# Towns first: they get their name where a vehicle's would be in the way.
	var named: Array[MinimapPlace] = _icons.places.duplicate()
	named.append_array(_vehicles.names())
	_labels.places = named
	_labels.keep_clear = _icons.icon_boxes(view)
	# The arrow of the player is always in the middle.
	_labels.keep_clear.append(Rect2(_player.position - size / 2.0, _player.size))
	_labels.show_view(view)
	_rim.show_view(view)
