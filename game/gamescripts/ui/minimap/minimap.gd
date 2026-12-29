## The round map in the corner of the HUD: the land around the player like on an old survey map. It turns with the player,
## so what lies ahead is always at the top, and it shows more of the world the faster the player travels.
##
## This class only brings the parts together, once per frame:
##   MinimapView    which piece of the world is shown, and where a place in the world lies on the map
##   MinimapZoom    how large that piece is, by the player's speed
##   MinimapGround  draws the land
##   MinimapLines   draws roads and tracks
##   MinimapIcons   draws stations, towns, industries and depots (MinimapPlaces finds them)
##   MinimapRim     draws the rim with N, E, S and W
## All drawing parts get the same view, so they always fit together. doc/minimap.md has the overview.
class_name Minimap extends Control

var view := MinimapView.new()
var zoom := MinimapZoom.new()

@onready var _ground: MinimapGround = %Ground
@onready var _lines: MinimapLines = %Lines
@onready var _icons: MinimapIcons = %Icons
@onready var _rim: MinimapRim = %Rim


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	# This control lives in the main viewport, so this is the player's camera, walking or in a vehicle. There is none for a
	# moment while a map loads.
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null or not _ground.follow_world(GlobalState.world_container):
		return
	zoom.follow(MinimapZoom.player_speed_kmh(), delta)
	view.metres_across = zoom.metres_across
	view.look_from(camera)
	refresh()


## Draw everything as `view` says.
func refresh() -> void:
	view.pixels_across = _ground.size.x
	_ground.show_view(view)
	_lines.show_view(view)
	_icons.show_view(view)
	_rim.show_view(view)
