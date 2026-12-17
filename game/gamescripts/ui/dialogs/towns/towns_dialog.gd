## Every town of the map in one list (TownList: name, stations, waiting passengers), redrawn every few
## seconds while open so the player can watch passengers gather and leave. Opened with T (lines plan
## 7d-1b).
##
## "Show town…" above the list, a double-click or Enter on a row opens that town's screen (TownDialog,
## 7d-2a) on top; closing it returns here.
class_name TownsDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/towns/towns_dialog.tscn"

@onready var _list: TownList = %TownList
@onready var _show_town: Button = %ShowTown


static func create() -> TownsDialog:
	return (load(SCENE_PATH) as PackedScene).instantiate() as TownsDialog


func _ready() -> void:
	_list.town_selected.connect(_on_town_selected)
	_list.town_activated.connect(show_town)
	_show_town.pressed.connect(func() -> void: show_town(_list.selected_town()))
	_on_town_selected(_list.selected_town())
	%CancelButton.grab_focus()


func _on_town_selected(town: TownData) -> void:
	_show_town.disabled = town == null


## Open `town`'s screen on top of the list; returns it (null without a town).
func show_town(town: TownData) -> TownDialog:
	if town == null:
		return null
	var dialog := TownDialog.create(town)
	get_tree().root.add_child(dialog)
	return dialog
