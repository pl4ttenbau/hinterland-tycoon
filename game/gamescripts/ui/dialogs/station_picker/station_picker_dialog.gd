## Picks any number of stations from a long list in a dialog of its own: a StationChecklist (search,
## checkboxes, count) with Done and Cancel. For pickers inline in another dialog, use the
## StationChecklist directly.
##
## The dialog only edits its own copy of the selection and hands the result back: closed(result)
## carries an Array[int] of the chosen numbers on Done (in the order the choices were given), and
## null on Cancel or Escape. The caller decides what the numbers mean.
class_name StationPickerDialog extends ConfirmDialog

const SCENE_PATH = "res://scenes/ui/dialogs/station_picker/station_picker_dialog.tscn"

var _choices: Dictionary[int, String] = {}
var _ticked: Array[int] = []

@onready var _checklist: StationChecklist = %Checklist


## `choices` maps numbers to labels, shown in that order; `selected` are ticked at the start.
static func create(choices: Dictionary[int, String], selected: Array[int], heading: String = "Choose stations") -> StationPickerDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as StationPickerDialog
	dialog._choices = choices
	dialog._ticked = selected
	dialog.title_text = heading
	return dialog


func _ready() -> void:
	# Done (OK) is wired by ConfirmDialog, Cancel by GameDialog.
	_checklist.set_choices(_choices, _ticked)
	_checklist.focus_search()


## Done: hand back the ticked numbers, in the order of the choices.
func submit() -> String:
	close_with(_checklist.selected())
	return ""
