## The Towns tab of the WorldDialog: every town of the map in one list (TownList: name, stations, waiting
## passengers), redrawn every few seconds while shown so the player can watch passengers gather and leave.
##
## "Show town…" above the list, a double-click or Enter on a row opens that town's screen (TownDialog,
## lines plan 7d-2a) on top; closing it returns here.
class_name TownsTab extends VBoxContainer

@onready var _list: TownList = %TownList
@onready var _show_town: Button = %ShowTown


func _ready() -> void:
	_list.town_selected.connect(_on_town_selected)
	_list.town_activated.connect(show_town)
	_show_town.pressed.connect(func() -> void: show_town(_list.selected_town()))
	_on_town_selected(_list.selected_town())


func _on_town_selected(town: TownData) -> void:
	_show_town.disabled = town == null


## Open `town`'s screen on top of the dialog; returns it (null without a town).
func show_town(town: TownData) -> TownDialog:
	if town == null:
		return null
	var dialog := TownDialog.create(town)
	get_tree().root.add_child(dialog)
	return dialog
