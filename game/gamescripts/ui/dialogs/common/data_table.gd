@icon("res://assets/icons/icon_table_ui.svg")
## Base of our lists: a table with one row per entry (a town, a line, a vehicle), of which one can be selected.
##
## It does what all of them need: the columns, the redraw that keeps the same entry selected, the note shown
## instead of an empty table, and, for lists whose numbers change all the time, a redraw every few seconds.
##
## A click on a column header sorts by that column: numbers highest first, text A to Z. A second click turns
## the order around, a third goes back to the list's own order. An arrow in the header shows it.
##
## Single cells can be links (_is_link()): shown in the accent colour with a hand cursor, a click opens
## something, while a click anywhere else in the row only selects it.
##
## A list extends this and says what is in it: _titles(), _entries() and _cells() are needed, the other
## functions under "For subclasses" only where the default does not fit. Its scene has this script's class on
## a VBoxContainer with these children, found by type, so their names are free:
## - a Tree: the table
## - a Label: the note for an empty table
## - a Timer, only for lists that redraw themselves
class_name DataTable extends VBoxContainer

## After every redraw.
signal refreshed

## The key of the selected entry (null: none). Rows are rebuilt on every redraw, so the selection is
## remembered by entry, not by row.
var _selected_key: Variant = null
## A redraw selects the same entry again; that is no new selection.
var _refreshing: bool = false
## The column the player sorts by (-1: none, the order _entries() gives), and which way round.
var _sort_column: int = -1
var _sort_descending: bool = false
## How often that header was clicked: 1 first order, 2 turned around.
var _sort_clicks: int = 0

@onready var _table: Tree = _child_of_type(Tree)
@onready var _empty: Label = _child_of_type(Label)
@onready var _timer: Timer = _child_of_type(Timer)


## A list with a _ready() of its own prepares what _entries() reads first and then calls super().
func _ready() -> void:
	_set_up_columns()
	_table.item_selected.connect(_on_item_selected)
	_table.item_activated.connect(_on_item_activated)
	_table.column_title_clicked.connect(_on_column_title_clicked)
	# Deferred: the tree is still busy with the click and refuses changes until it is done.
	_table.item_mouse_selected.connect(_on_item_mouse_selected, CONNECT_DEFERRED)
	_table.gui_input.connect(_on_table_input)
	if _timer != null:
		_timer.wait_time = _refresh_seconds()
		_timer.timeout.connect(refresh)
	# Also while hidden, e.g. in a tab that is not open yet: its rows are there from the start.
	refresh()
	_run_timer()
	visibility_changed.connect(_on_visibility_changed)


#region For subclasses
## The column headers. The first column is the entry's name.
func _titles() -> Array[String]:
	return []


## What to show, one row each, in this order.
func _entries() -> Array:
	return []


## The texts of an entry's row, one per column.
func _cells(_entry: Variant) -> PackedStringArray:
	return PackedStringArray()


## What to sort an entry's row by in this column; `text` is its cell. Numbers are compared as numbers, texts
## as people read them ("Town 2" before "Town 10"). Override where the text sorts wrongly ("every 3 min").
func _sort_value(_entry: Variant, _column: int, text: String) -> Variant:
	return text.to_float() if text.is_valid_float() else text


## Least width of a column in pixels.
func _column_width(_column: int) -> int:
	return 90


## The column that takes the spare width.
func _wide_column() -> int:
	return 0


## More than text in a row: an icon or a colour.
func _decorate(_item: TreeItem, _entry: Variant) -> void:
	pass


## How often a list with a Timer redraws while it is shown, in real seconds.
func _refresh_seconds() -> float:
	return 3.0


## What a row remembers of its entry; the entry itself by default. Entries that can be freed while the list
## is open, such as vehicles, give an id instead, and _entry_of() finds them again.
func _key_of(entry: Variant) -> Variant:
	return entry


## The entry with this key, or null if it is gone.
func _entry_of(key: Variant) -> Variant:
	return key


## Another entry was selected, or the selection was lost (null). Not called by a redraw that keeps it.
func _on_entry_selected(_entry: Variant) -> void:
	pass


## Whether this cell is a link. _on_link_clicked() then says what it opens.
func _is_link(_entry: Variant, _column: int) -> bool:
	return false


## A link was clicked.
func _on_link_clicked(_entry: Variant, _column: int) -> void:
	pass


## A row was double-clicked or confirmed with Enter.
func _on_entry_activated(_entry: Variant) -> void:
	pass
#endregion


#region Selection
## The selected entry, or null.
func selected_entry() -> Variant:
	return _entry_of(_selected_key) if _selected_key != null else null


## Select an entry's row, like a click on it, and scroll there. Nothing happens if it has no row.
func select_entry(entry: Variant) -> void:
	for item: TreeItem in _table.get_root().get_children():
		if item.get_metadata(0) == _key_of(entry):
			item.select(0)
			_table.scroll_to_item(item)
			_on_item_selected()
			return


func _on_item_selected() -> void:
	if _refreshing:
		return
	var item: TreeItem = _table.get_selected()
	var key: Variant = item.get_metadata(0) if item != null else null
	if key != _selected_key:
		_selected_key = key
		_on_entry_selected(selected_entry())


func _on_item_activated() -> void:
	var item: TreeItem = _table.get_selected()
	if item != null:
		_on_entry_activated(_entry_of(item.get_metadata(0)))
#endregion


#region Links
func _on_item_mouse_selected(at: Vector2, mouse_button: int) -> void:
	if mouse_button == MOUSE_BUTTON_LEFT:
		_click_cell(_table.get_item_at_position(at), _table.get_column_at_position(at))


func _click_cell(item: TreeItem, column: int) -> void:
	if item == null or column < 0:
		return
	var entry: Variant = _entry_of(item.get_metadata(0))
	if entry != null and _is_link(entry, column):
		_on_link_clicked(entry, column)


## The hand cursor over a link.
func _on_table_input(event: InputEvent) -> void:
	if not event is InputEventMouseMotion:
		return
	var item: TreeItem = _table.get_item_at_position(event.position)
	var column: int = _table.get_column_at_position(event.position)
	var entry: Variant = _entry_of(item.get_metadata(0)) if item != null and column >= 0 else null
	var over_link: bool = entry != null and _is_link(entry, column)
	_table.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if over_link else Control.CURSOR_ARROW
#endregion


#region Drawing
## Redraw every row with the current entries, keeping the same one selected. Rows are rebuilt as a whole;
## with a few dozen of them that is simpler than tracking each one, and fast enough.
func refresh() -> void:
	_refreshing = true
	_table.clear()
	var root: TreeItem = _table.create_item()
	var entries: Array = _entries()
	var rows: Array[Dictionary] = []
	for entry: Variant in entries:
		rows.append({entry = entry, cells = _cells(entry), place = rows.size()})
	_sort_rows(rows)
	for shown: Dictionary in rows:
		_add_row(root, shown.entry, shown.cells)
	_refreshing = false
	_empty.visible = entries.is_empty()
	_table.visible = not entries.is_empty()
	# The selected entry is gone: report the lost selection.
	if _selected_key != null and _table.get_selected() == null:
		_selected_key = null
		_on_entry_selected(null)
	refreshed.emit()


func _add_row(root: TreeItem, entry: Variant, cells: PackedStringArray) -> void:
	var item: TreeItem = _table.create_item(root)
	for column: int in range(cells.size()):
		item.set_text(column, cells[column])
		if _is_link(entry, column):
			item.set_custom_color(column, _table.get_theme_color(&"font_color", &"AccentLabel"))
	var key: Variant = _key_of(entry)
	item.set_metadata(0, key)
	_decorate(item, entry)
	if _selected_key != null and key == _selected_key:
		item.select(0)


func _set_up_columns() -> void:
	var titles: Array[String] = _titles()
	_table.columns = titles.size()
	_table.column_titles_visible = true
	_table.hide_root = true
	_table.select_mode = Tree.SELECT_ROW
	for column: int in range(titles.size()):
		_table.set_column_title(column, titles[column])
		_table.set_column_title_alignment(column, HORIZONTAL_ALIGNMENT_LEFT)
		_table.set_column_expand(column, column == _wide_column())
		_table.set_column_custom_minimum_width(column, _column_width(column))
#endregion


#region Sorting
func _on_column_title_clicked(column: int, mouse_button: int) -> void:
	if mouse_button != MOUSE_BUTTON_LEFT:
		return
	if column != _sort_column:
		_sort_column = column
		_sort_clicks = 1
		_sort_descending = _starts_descending(column)
	elif _sort_clicks == 1:
		_sort_clicks = 2
		_sort_descending = not _sort_descending
	else:
		_sort_column = -1
		_sort_clicks = 0
	_show_sort_arrow()
	refresh()


## Numbers start with the highest: the player looks for the most people waiting, not the fewest. Override for a
## column where the lowest matters most, such as a distance.
func _starts_descending(column: int) -> bool:
	for entry: Variant in _entries():
		if not _sort_value(entry, column, _cells(entry)[column]) is String:
			return true
	return false


## Sorts by the chosen column. Equal rows keep the list's own order (`place`), so they don't swap places on
## every redraw.
func _sort_rows(rows: Array[Dictionary]) -> void:
	if _sort_column < 0:
		return
	for shown: Dictionary in rows:
		shown.value = _sort_value(shown.entry, _sort_column, shown.cells[_sort_column])
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var order: int = _compare(a.value, b.value)
		if order == 0:
			return a.place < b.place
		return order > 0 if _sort_descending else order < 0)


## -1, 0 or 1. In a column with both (a number, or "—" for none), numbers count as higher than texts.
func _compare(a: Variant, b: Variant) -> int:
	if a is String and b is String:
		return (a as String).naturalnocasecmp_to(b)
	if a is String or b is String:
		return -1 if a is String else 1
	return 0 if a == b else (-1 if a < b else 1)


func _show_sort_arrow() -> void:
	var titles: Array[String] = _titles()
	for column: int in range(titles.size()):
		var arrow: String = "" if column != _sort_column else (" ↓" if _sort_descending else " ↑")
		_table.set_column_title(column, titles[column] + arrow)
#endregion


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		# Catch up at once: the numbers may be minutes old after the list was hidden.
		refresh()
	_run_timer()


## Count only while the table can be seen: nobody looks at a hidden list.
func _run_timer() -> void:
	if _timer == null:
		return
	if is_visible_in_tree():
		_timer.start()
	else:
		_timer.stop()


func _child_of_type(type: Variant) -> Node:
	for child: Node in get_children():
		if is_instance_of(child, type):
			return child
	return null
