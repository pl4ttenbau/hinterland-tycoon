## An illuminated push key from a control board: a bakelite cap with icon and label, and a slim strip
## lamp along its bottom edge that glows amber while the key is on. One of several independent
## on/off choices, where a CheckBox would look like office software (the stop service dialog's goods,
## StopTransferPanel). For one choice out of a few, use the LampSelector instead.
##
## A plain Button in toggle mode, so ticking, focus, keyboard and `toggled` work as usual. The
## `LampKey` theme variation (hinterland_theme.tres) draws the cap, leaves room for the lamp at the
## bottom (content_margin_bottom) and uses the pressed-in face while on; this script only adds the
## lamp and switches it with the button state.
##
## A tool script, so scenes show the lamp in the editor too (e.g. theme_preview.tscn). The lamp is an
## internal child, so it is never saved into a scene.
@tool
class_name LampKey extends Button

const LAMP_ON = preload("res://assets/ui/theme/textures/lamp_strip_amber.svg")
const LAMP_OFF = preload("res://assets/ui/theme/textures/lamp_strip_off.svg")
## The lamp's size on screen and its gap above the key's bottom edge, in pixels. The gap keeps it
## inside the cap's raised rim; the theme's bottom content margin keeps the label clear of it.
const LAMP_SIZE := Vector2(40, 10)
const LAMP_BOTTOM_GAP := 12.0

## The strip lamp, created with the key.
var lamp: TextureRect


## A key labelled `label_text`, with `key_icon` (may be null) left of the label.
static func create(label_text: String, key_icon: Texture2D = null) -> LampKey:
	var key := LampKey.new()
	key.text = label_text
	key.icon = key_icon
	return key


func _init() -> void:
	toggle_mode = true
	theme_type_variation = &"LampKey"
	lamp = TextureRect.new()
	lamp.name = "Lamp"
	lamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lamp.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	lamp.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# Centred on the bottom edge, whatever width the label gives the key.
	lamp.anchor_left = 0.5
	lamp.anchor_right = 0.5
	lamp.anchor_top = 1.0
	lamp.anchor_bottom = 1.0
	lamp.offset_left = -LAMP_SIZE.x / 2.0
	lamp.offset_right = LAMP_SIZE.x / 2.0
	lamp.offset_top = -LAMP_BOTTOM_GAP - LAMP_SIZE.y
	lamp.offset_bottom = -LAMP_BOTTOM_GAP
	add_child(lamp, false, Node.INTERNAL_MODE_FRONT)
	toggled.connect(_show_lamp.unbind(1))
	_show_lamp()


## Light the lamp while on. Called on every toggle; call it after set_pressed_no_signal() too, which
## changes the button without `toggled` (set_on() does both).
func _show_lamp() -> void:
	lamp.texture = LAMP_ON if button_pressed and not disabled else LAMP_OFF


## Switch the key on or off without emitting `toggled`, e.g. to show a saved state.
func set_on(on: bool) -> void:
	set_pressed_no_signal(on)
	_show_lamp()


## Whether the lamp is lit (the key is on and usable).
func is_lit() -> bool:
	return lamp.texture == LAMP_ON
