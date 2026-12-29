## The compass in the corner of the HUD: a real 3D model, rendered in a small world of its own (the
## SubViewport below) and shown here as a picture. The whole compass turns, so its red needle and the
## printed N always point north as seen from the player's camera: they point up on the screen when
## the player looks north, and left when the player looks east.
##
## North is -Z on every map (row 0 of a heightmap is its northern edge, see WorldUtils). The model is
## built the same way: with no rotation its N lies towards -Z.
##
## The compass camera stands still and looks down at a slant, for a nice perspective. It does not
## copy the player's pitch: someone looking at the horizon would see the dial edge-on.
class_name HudCompass extends TextureRect

## Smallest turn (radians, about 0.06°) worth a new picture. The compass is only rendered when the
## player turns, so it costs nothing while they look straight ahead.
const REDRAW_ANGLE: float = 0.001

## Heading of the last rendered picture; NAN makes sure the first frame renders one.
var _drawn_heading: float = NAN

@onready var _viewport: SubViewport = $Viewport
@onready var _compass: Node3D = $Viewport/Compass


func _ready() -> void:
	# Set here and not in the scene: a ViewportTexture saved in a scene needs a path that breaks when
	# this scene is placed inside another one.
	texture = _viewport.get_texture()


func _process(_delta: float) -> void:
	# This control lives in the main viewport, so this is the player's camera (walking or in a
	# vehicle), never the compass's own one. There is none for a moment while a map loads.
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null or not is_visible_in_tree():
		return
	show_heading(heading_of(camera.global_basis))


## Turns the compass for a camera with this heading (see heading_of) and orders one new picture.
func show_heading(heading: float) -> void:
	# With NAN the comparison is false, so the first call always draws.
	if absf(angle_difference(_drawn_heading, heading)) < REDRAW_ANGLE:
		return
	_drawn_heading = heading
	# The world seems to turn against the viewer, and the compass turns with the world.
	_compass.rotation.y = -heading
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## Rotation of a camera around the vertical axis in radians: 0 looks north (-Z), PI/2 west, -PI/2 east.
## It is read from the camera's right-hand side, not from its view direction: the right-hand side
## stays level when the camera pitches, so the heading is sound even when looking straight down.
static func heading_of(camera_basis: Basis) -> float:
	return atan2(-camera_basis.x.z, camera_basis.x.x)
