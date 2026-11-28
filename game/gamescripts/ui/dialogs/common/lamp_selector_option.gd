## One position of a LampSelector: nameplate, round button and status lamp, laid out like the brake
## and direction switches of the driving controls. Decoration only; the LampSelector decides which
## option is selected and calls show_selected().
class_name LampSelectorOption extends VBoxContainer

const SCENE_PATH := "res://scenes/ui/dialogs/common/lamp_selector_option.tscn"
const LAMP_OFF = preload("res://assets/ui/theme/textures/lamp_off.svg")

## The round toggle button the player clicks.
var button: Button
## The lamp's look while selected.
var _lamp_on: Texture2D
var _tint: Color = Color.WHITE


static func create(title: String, letter: String, tooltip: String, lamp: Texture2D, tint: Color) -> LampSelectorOption:
	var option := (load(SCENE_PATH) as PackedScene).instantiate() as LampSelectorOption
	option.get_node("%Nameplate").text = title
	option.button = option.get_node("%Button")
	option.button.text = letter
	option.button.tooltip_text = tooltip if not tooltip.is_empty() else title
	option._lamp_on = lamp
	option._tint = tint
	option.show_selected(false)
	return option


## Light the lamp and press the button (true), or darken and release them.
func show_selected(on: bool) -> void:
	button.set_pressed_no_signal(on)
	var lamp: TextureRect = get_node("%Lamp")
	lamp.texture = _lamp_on if on else LAMP_OFF
	lamp.modulate = _tint if on else Color.WHITE
