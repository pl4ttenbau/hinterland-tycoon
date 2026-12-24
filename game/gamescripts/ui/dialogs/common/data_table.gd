@icon("res://assets/icons/icon_table_ui.svg")
## Base of our lists: a table with one row per entry (a town, a line, a vehicle), of which one can be selected.
##
## It does what all of them need: the columns, the redraw that keeps the same entry selected, the note shown
## instead of an empty table, and, for lists whose numbers change all the time, a redraw every few seconds.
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

@onready var _table: Tree = _child_of_type(Tree)
@onready var _empty: Label = _child_of_type(Label)
@onready var _timer: Timer = _child_of_type(Timer)


## A list with a _ready() of its own prepares what _entries() reads first and then calls super().
func _ready() -> void:
	_set_up_columns()
	_table.item_selected.connect(_on_item_selected)
	_table.item_activated.connect(_on_item_activated)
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


## A row was double-clicked or confirmed with Enter.
func _on_entry_activated(_entry: Variant) -> void:
	pass
#endregion


#region Selection
## The selected entry, or null.
func selected_entry() -> Variant:
	return _entry_of(_selected_key) if _selected_key != null else null


## Select an entry's row, like a click on it. Nothing happens if it has no row.
func select_entry(entry: Variant) -> void:
	for item: TreeItem in _table.get_root().get_children():
		if item.get_metadata(0) == _key_of(entry):
			item.select(0)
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


#region Drawing
## Redraw every row with the current entries, keeping the same one selected. Rows are rebuilt as a whole;
## with a few dozen of them that is simpler than tracking each one, and fast enough.
func refresh() -> void:
	_refreshing = true
	_table.clear()
	var root: TreeItem = _table.create_item()
	var entries: Array = _entries()
	for entry: Variant in entries:
		_add_row(root, entry)
	_refreshing = false
	_empty.visible = entries.is_empty()
	_table.visible = not entries.is_empty()
	# The selected entry is gone: report the lost selection.
	if _selected_key != null and _table.get_selected() == null:
		_selected_key = null
		_on_entry_selected(null)
	refreshed.emit()


func _add_row(root: TreeItem, entry: Variant) -> void:
	var item: TreeItem = _table.create_item(root)
	var cells: PackedStringArray = _cells(entry)
	for column: int in range(cells.size()):
		item.set_text(column, cells[column])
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
