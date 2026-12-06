## A cab-style selector switch: one round button per option, each with a nameplate above and a status
## lamp below, like the brake and direction switches of the driving controls (BrakeReversePanel).
## Exactly one option is selected; its lamp lights in the option's colour, the others stay dark.
##
## Options come from data (add_option()), so the switch knows nothing about what it selects: the stop
## service dialog uses it for Auto / Custom / Pass through, other dialogs can use it for any small
## one-of-a-few choice. Each option is a LampSelectorOption scene; the buttons share a ButtonGroup, so
## clicking one releases the others, and they take keyboard focus like any button.
class_name LampSelector extends HBoxContainer

## The player chose another option. Not emitted by select().
signal selected(key: StringName)

const LAMP_GREEN = preload("res://assets/ui/theme/textures/lamp_green.svg")
const LAMP_AMBER = preload("res://assets/ui/theme/textures/lamp_amber.svg")

var _group := ButtonGroup.new()
## Key -> its option, in the order added.
var _options: Dictionary[StringName, LampSelectorOption] = {}
var _current: StringName = &""


func _ready() -> void:
	add_theme_constant_override("separation", 16)
	alignment = BoxContainer.ALIGNMENT_CENTER


## Add an option: `key` is what selected() reports, `title` the nameplate, `letter` the button face,
## `lamp` and `tint` the lamp's look while selected. The first option added starts selected.
func add_option(key: StringName, title: String, letter: String, tooltip: String = "",
		lamp: Texture2D = LAMP_GREEN, tint: Color = Color.WHITE) -> void:
	var option := LampSelectorOption.create(title, letter, tooltip, lamp, tint)
	option.button.button_group = _group
	option.button.toggled.connect(_on_toggled.bind(key))
	add_child(option)
	_options[key] = option
	if _current.is_empty():
		select(key)


## Select `key` without emitting selected (e.g. to show a saved value). Unknown keys are ignored.
func select(key: StringName) -> void:
	if not _options.has(key):
		return
	_current = key
	for option_key: StringName in _options:
		_options[option_key].show_selected(option_key == key)


## The selected option's key, or &"" before any option was added.
func selected_key() -> StringName:
	return _current


## The button of option `key`, e.g. to focus it or to press it in a test.
func option_button(key: StringName) -> Button:
	return _options[key].button if _options.has(key) else null


func _on_toggled(pressed: bool, key: StringName) -> void:
	if not pressed or key == _current:
		return
	select(key)
	selected.emit(key)
