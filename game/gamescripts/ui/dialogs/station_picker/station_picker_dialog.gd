## Picks any number of stations from a long list, e.g. the destination interchanges of a passenger
## route action (RoadRouteActionsEditor). A search field on top filters and ranks as you type
## (FuzzyMatch: "kn" or "str kni" finds "Stralsund-Knieper"); every station is a checkbox below.
##
## The dialog only edits its own copy of the selection and hands the result back: closed(result)
## carries an Array[int] of the chosen numbers on Done (in the order the choices were given), and
## null on Cancel or Escape. The caller decides what the numbers mean.
##
## Keyboard, so picking stays quick:
##   - typing filters right away, best match on top;
##   - Enter ticks or unticks the best match and selects the search text, so the next station can be
##     typed straight over it;
##   - Down moves from the search field into the list, where Space toggles as usual.
class_name StationPickerDialog extends ConfirmDialog

const SCENE_PATH = "res://scenes/ui/dialogs/station_picker/station_picker_dialog.tscn"

## Number -> label, in display order.
var _choices: Dictionary[int, String] = {}
## The numbers ticked so far (used as a set).
var _selected: Dictionary[int, bool] = {}
## Number -> its checkbox row.
var _rows: Dictionary[int, CheckBox] = {}

@onready var _search: LineEdit = %Search
@onready var _list: VBoxContainer = %Rows
@onready var _count: Label = %Count


## `choices` maps numbers to labels, shown in that order; `selected` are ticked at the start.
static func create(choices: Dictionary[int, String], selected: Array[int], heading: String = "Choose stations") -> StationPickerDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as StationPickerDialog
	dialog._choices = choices
	for num: int in selected:
		if choices.has(num):
			dialog._selected[num] = true
	dialog.title_text = heading
	return dialog


func _ready() -> void:
	# 1. Wiring. Done (OK) is wired by ConfirmDialog, Cancel by GameDialog.
	_search.text_changed.connect(_filter.unbind(1))
	_search.text_submitted.connect(_toggle_best.unbind(1))
	_search.gui_input.connect(_on_search_input)
	%SelectShown.pressed.connect(_set_shown.bind(true))
	%ClearShown.pressed.connect(_set_shown.bind(false))
	# 2. Content: one checkbox per station, the box left of the name.
	for num: int in _choices:
		var row := CheckBox.new()
		row.text = _choices[num]
		row.button_pressed = _selected.has(num)
		row.toggled.connect(_on_row_toggled.bind(num))
		_list.add_child(row)
		_rows[num] = row
	_refresh_count()
	# 3. Focus: ready to type.
	_search.grab_focus()


## Done: hand back the ticked numbers, in the order of the choices.
func submit() -> String:
	var result: Array[int] = []
	for num: int in _choices:
		if _selected.has(num):
			result.append(num)
	close_with(result)
	return ""


#region Search
## Show the rows matching the search text, best match first; all rows in their order when empty.
func _filter() -> void:
	var query: String = _search.text.strip_edges()
	var ranked: Array[Array] = [] # [score, original index, num]
	var index: int = 0
	for num: int in _choices:
		var match_score: float = FuzzyMatch.score(query, _choices[num])
		_rows[num].visible = match_score != FuzzyMatch.NONE
		if _rows[num].visible:
			ranked.append([match_score, index, num])
		index += 1
	# Stable: equal scores keep the choices' order.
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	for position: int in range(ranked.size()):
		_list.move_child(_rows[ranked[position][2]], position)
	_refresh_count()

## Enter in the search field: toggle the best match, then select the text for the next search.
func _toggle_best() -> void:
	var best: CheckBox = _first_shown()
	if best != null:
		best.button_pressed = not best.button_pressed
	_search.select_all()

## Down in the search field moves into the list.
func _on_search_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_down"):
		var first: CheckBox = _first_shown()
		if first != null:
			first.grab_focus()
			_search.accept_event()

func _first_shown() -> CheckBox:
	for row: Node in _list.get_children():
		if row is CheckBox and row.visible:
			return row
	return null
#endregion

#region Selection
func _on_row_toggled(pressed: bool, num: int) -> void:
	if pressed:
		_selected[num] = true
	else:
		_selected.erase(num)
	_refresh_count()

## Tick or untick every row the search shows (all rows when the search is empty).
func _set_shown(pressed: bool) -> void:
	for num: int in _rows:
		if _rows[num].visible:
			_rows[num].button_pressed = pressed

func _refresh_count() -> void:
	var shown: int = 0
	for num: int in _rows:
		shown += 1 if _rows[num].visible else 0
	_count.text = "%d selected · %d of %d shown" % [_selected.size(), shown, _choices.size()]
#endregion
