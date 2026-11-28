## A searchable checklist of stations: a search field that filters and ranks as you type (FuzzyMatch:
## "kn" or "str kni" finds "Stralsund-Knieper"), one checkbox per station below, and a footer with the
## count and "Tick shown" / "Untick shown". Used inside StationPickerDialog and inline in the stop
## service dialog's transfer panels (StopTransferPanel).
##
## Knows nothing about what the numbers mean: give it number -> label pairs (set_choices()), read the
## ticked numbers back (selected()). Emits selection_changed on every tick.
##
## Keyboard, so picking stays quick:
##   - typing filters right away, best match on top;
##   - Enter ticks or unticks the best match and selects the search text, so the next station can be
##     typed straight over it;
##   - Down moves from the search field into the list, where Space toggles as usual.
class_name StationChecklist extends VBoxContainer

signal selection_changed()

## Height of the scrolling list, in pixels: tall in the picker dialog, short inline in a panel.
@export var list_height: float = 380.0

## Number -> label, in display order.
var _choices: Dictionary[int, String] = {}
## The numbers ticked so far (used as a set).
var _selected: Dictionary[int, bool] = {}
## Number -> its checkbox row.
var _rows: Dictionary[int, CheckBox] = {}

@onready var _search: LineEdit = %Search
@onready var _list: VBoxContainer = %Rows
@onready var _count: Label = %Count


func _ready() -> void:
	_search.text_changed.connect(_filter.unbind(1))
	_search.text_submitted.connect(_toggle_best.unbind(1))
	_search.gui_input.connect(_on_search_input)
	%SelectShown.pressed.connect(_set_shown.bind(true))
	%ClearShown.pressed.connect(_set_shown.bind(false))
	%Scroll.custom_minimum_size.y = list_height
	_build_rows()


## `choices` maps numbers to labels, shown in that order; `ticked` start ticked. Callable before or
## after the checklist enters the tree.
func set_choices(choices: Dictionary[int, String], ticked: Array[int]) -> void:
	_choices = choices
	_selected.clear()
	for num: int in ticked:
		if choices.has(num):
			_selected[num] = true
	if is_node_ready():
		_build_rows()


## The ticked numbers, in the order of the choices.
func selected() -> Array[int]:
	var result: Array[int] = []
	for num: int in _choices:
		if _selected.has(num):
			result.append(num)
	return result


## Put the cursor into the search field, ready to type.
func focus_search() -> void:
	_search.grab_focus()


## The top row the search shows, or null when it shows none.
func first_shown() -> CheckBox:
	for row: Node in _list.get_children():
		if row is CheckBox and row.visible:
			return row
	return null


## One checkbox per station, the box left of the name.
func _build_rows() -> void:
	for row: Node in _list.get_children():
		row.free()
	_rows.clear()
	for num: int in _choices:
		var row := CheckBox.new()
		row.text = _choices[num]
		row.button_pressed = _selected.has(num)
		row.toggled.connect(_on_row_toggled.bind(num))
		_list.add_child(row)
		_rows[num] = row
	_filter()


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
	var best: CheckBox = first_shown()
	if best != null:
		best.button_pressed = not best.button_pressed
	_search.select_all()

## Down in the search field moves into the list.
func _on_search_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_down"):
		var first: CheckBox = first_shown()
		if first != null:
			first.grab_focus()
			_search.accept_event()
#endregion


#region Selection
func _on_row_toggled(pressed: bool, num: int) -> void:
	if pressed:
		_selected[num] = true
	else:
		_selected.erase(num)
	_refresh_count()
	selection_changed.emit()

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
