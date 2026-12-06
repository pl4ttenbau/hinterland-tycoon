## Asks for a new line's name and kind (Line Manager step 3), from "New line…" in the Lines dialog.
## Create makes the line in the store with an empty route and hands it to `on_created`; the Lines
## dialog then opens the route dialog on it, so the stops come right after.
##
## The name may stay empty: the line then goes by "Line <num>". A name another line already has is
## refused (LineStore.name_error()) and the dialog stays open.
class_name NewLineDialog extends ConfirmDialog

const SCENE_PATH = "res://scenes/ui/dialogs/lines/new_line_dialog.tscn"
## The kinds offered, in picker order: EnumInfrDomain values and their labels (as in LineList).
const KINDS: Array[StringName] = [EnumInfrDomain.ROAD, EnumInfrDomain.TRAM, EnumInfrDomain.RAIL]
const KIND_LABELS: Array[String] = ["Buses and trucks", "Trams", "Trains"]

## The store the line is made in.
var lines: LineStore
## Called with the new line once it is made.
var on_created: Callable
## The line made by the last successful submit(), or null.
var created: TransitLine

@onready var _name: LineEdit = %LineName
@onready var _kind: OptionButton = %LineKind


static func create(store: LineStore, handler: Callable = Callable()) -> NewLineDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as NewLineDialog
	dialog.lines = store
	dialog.on_created = handler
	return dialog


func _ready() -> void:
	_kind.clear()
	for index: int in KINDS.size():
		_kind.add_item(KIND_LABELS[index], index)
	_kind.select(0)
	_name.text_submitted.connect(confirm.unbind(1))
	_name.grab_focus()


## Pick the kind `mode` (an EnumInfrDomain value in KINDS).
func select_kind(mode: StringName) -> void:
	_kind.select(maxi(KINDS.find(mode), 0))


## The kind picked, an EnumInfrDomain value.
func picked_kind() -> StringName:
	return KINDS[clampi(_kind.selected, 0, KINDS.size() - 1)]


func submit() -> String:
	if lines == null:
		return "Lines are unavailable in this game."
	var wanted: String = _name.text.strip_edges()
	if not wanted.is_empty():
		var error: String = lines.name_error(wanted)
		if not error.is_empty():
			return error
	created = lines.create(picked_kind(), RoutePlan.new(), wanted)
	if on_created.is_valid():
		on_created.call(created)
	return ""
