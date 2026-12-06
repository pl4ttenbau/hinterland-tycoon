## What a vehicle unloads and loads at a stop, as one table: a row per good (StopGoodsRow) with an
## Unload and a Load key, and under it one destinations line per direction for passengers
## (StopTargetsLine). Replaces two stacked panels of wrapping keys, which got crowded for vehicles
## that may carry many goods (a line without vehicles offers all of them).
##
##   For this stop        ↓ Unload   ↑ Load
##   🌾 Grains              [■]        [ ]  ┐
##   🍞 Bread               [ ]        [■]  │ scrolls past MAX_GOODS_HEIGHT
##   ▸ Other goods (14)                     ┘
##   Travellers
##   👤 Passenger           [■]        [■]
##   ↓ Going to: Knieper +2         [Choose…]
##   ↑ Going to: all 7 stations     [Choose…]
##
## Sections:
## - "For this stop" holds the goods that matter here (StopGoodsRelevance decides, the dialog passes
##   them to setup()), "Other goods" the rest, collapsed. A ticked good always sits in the first
##   section, so nothing saved is ever hidden; one ticked later stays where it is, so rows don't jump
##   under the mouse. With nothing relevant, "Other goods" starts open.
## - "Travellers" (passenger, tourist, soldier) below, with their two destination lines right under
##   them. They stay outside the scroll area: they are few, and their lines belong next to them.
##   For a vehicle carrying only travellers (a bus) they are the whole table, headed "Travellers".
## - The goods scroll once they are taller than MAX_GOODS_HEIGHT, so the dialog never outgrows the
##   screen. The scroll bar's room is always reserved, and the heading and travellers keep the same
##   gap on the right, so the keys line up in one column whether the goods scroll or not.
##
## The logic of each direction is a StopTransferColumn; this class only builds the rows, hands each
## column its keys and puts the actions of both together. So the layout (sections, scrolling) can
## change here without touching what gets ticked or saved.
class_name StopGoodsTable extends VBoxContainer

## Any key or destination ticked or unticked, in either direction.
signal changed()

## The goods' height in pixels beyond which they scroll: about eight rows.
const MAX_GOODS_HEIGHT := 320.0

var _unload: StopTransferColumn
var _load: StopTransferColumn
## Good key -> its row.
var _rows: Dictionary[StringName, StopGoodsRow] = {}
## Whether setup() was told which goods are relevant; without, it is one plain "Goods" list.
var _sectioned: bool = false

@onready var _relevant_rows: VBoxContainer = %RelevantRows
@onready var _other_rows: VBoxContainer = %OtherRows
@onready var _other_toggle: Button = %OtherToggle
@onready var _traveller_rows: VBoxContainer = %TravellerRows
@onready var _goods_scroll: ScrollContainer = %GoodsScroll


func _ready() -> void:
	%UnloadHeading.custom_minimum_size.x = StopGoodsRow.KEY_WIDTH
	%LoadHeading.custom_minimum_size.x = StopGoodsRow.KEY_WIDTH
	%UnloadHeading.text = "%s Unload" % StopServicePresentation.UNLOAD_MARK
	%LoadHeading.text = "%s Load" % StopServicePresentation.LOAD_MARK
	_unload = StopTransferColumn.new(RouteAction.Kind.UNLOAD, %UnloadTargets)
	_load = StopTransferColumn.new(RouteAction.Kind.LOAD, %LoadTargets)
	for direction: StopTransferColumn in columns():
		direction.changed.connect(changed.emit)
		direction.reset({})
	_other_toggle.toggled.connect(_show_other.unbind(1))
	%GoodsBody.minimum_size_changed.connect(_fit_scroll)
	# The scroll bar's room, kept free beside the heading and the travellers too (see class doc).
	var gap: float = _goods_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	%ScrollGap.custom_minimum_size.x = maxf(0.0, gap - (%Heading as HBoxContainer).get_theme_constant(&"separation"))
	%TravellersMargin.add_theme_constant_override(&"margin_right", int(gap))


## Offer the goods a vehicle with `capacity` carries (all goods when unknown) and `destinations` for
## passengers (interchange number -> label). `relevant` goods go first, the rest under "Other goods";
## with none given, everything is relevant (one plain list). Clears any ticks.
func setup(capacity: GoodsCapacity, destinations: Dictionary[int, String], relevant: Variant = null,
		catalog: Dictionary = GameTypes.resource_types) -> void:
	for old_row: StopGoodsRow in _rows.values():
		old_row.free()
	_rows.clear()
	_sectioned = relevant != null
	for direction: StopTransferColumn in columns():
		direction.reset(destinations, catalog)
	var keys: Array = catalog.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	for key: Variant in keys:
		var type: BaseGoodsType = catalog[key]
		if capacity != null and type.res_cat != capacity.goods_cat:
			continue
		var new_row := StopGoodsRow.create(type)
		_section_for(type, relevant).add_child(new_row)
		_rows[type.key] = new_row
		for direction: StopTransferColumn in columns():
			direction.add_key(type.key, new_row.key_for(direction.kind))
	%NoGoods.visible = _rows.is_empty()
	%Heading.visible = not _rows.is_empty()
	# Nothing relevant: the other goods are all there is, so show them.
	_other_toggle.set_pressed_no_signal(_relevant_rows.get_child_count() == 0)
	_refresh_sections()


## Where the row of `type` goes: travellers to their own section, other goods first when
## `relevant` (null: all) names them, else under "Other goods".
func _section_for(type: BaseGoodsType, relevant: Variant) -> VBoxContainer:
	if type.is_passenger():
		return _traveller_rows
	if relevant == null or (relevant as Array).has(type.key):
		return _relevant_rows
	return _other_rows


## Tick what `actions` say, each direction its own (see StopTransferColumn.merge()).
func show_actions(actions: Array[RouteAction], stops: Dictionary = {}) -> void:
	for direction: StopTransferColumn in columns():
		direction.show_actions(actions, stops)
	_promote_ticked()


## The actions both directions stand for, unloading first as it runs; empty when nothing is ticked.
func to_actions() -> Array[RouteAction]:
	var actions: Array[RouteAction] = []
	for direction: StopTransferColumn in columns():
		var action: RouteAction = direction.to_action()
		if action != null:
			actions.append(action)
	return actions


## The column of `kind`.
func column(kind: RouteAction.Kind) -> StopTransferColumn:
	return _unload if kind == RouteAction.Kind.UNLOAD else _load


## Both columns, in the order they run: unload, then load.
func columns() -> Array[StopTransferColumn]:
	return [_unload, _load]


## The row of `good`, or null when it isn't offered.
func row(good: StringName) -> StopGoodsRow:
	return _rows.get(good)


## Whether `good` is listed under "Other goods" now.
func is_other(good: StringName) -> bool:
	var found: StopGoodsRow = _rows.get(good)
	return found != null and found.get_parent() == _other_rows


## Move every ticked row out of "Other goods" into the first section, in name order, so a saved
## setup or the Auto guess is never hidden in the collapsed part.
func _promote_ticked() -> void:
	for other_row: Node in _other_rows.get_children():
		var good_row := other_row as StopGoodsRow
		if good_row.unload_key.button_pressed or good_row.load_key.button_pressed:
			_other_rows.remove_child(good_row)
			_relevant_rows.add_child(good_row)
			_relevant_rows.move_child(good_row, _sorted_index(_relevant_rows, good_row.good))
	_refresh_sections()


## Where a row for `good` belongs among `container`'s rows, which are in name order.
static func _sorted_index(container: Node, good: StringName) -> int:
	var index: int = 0
	for child: Node in container.get_children():
		if child is StopGoodsRow and String((child as StopGoodsRow).good) < String(good):
			index += 1
	return index


## Show what each section has: the "Other goods" toggle ("▸ Other goods (14)", open ▾) only with
## other goods, the goods' scroll area only with goods, the travellers' heading only under goods
## (alone, the travellers take the table's heading), and fit the scroll area to the goods.
func _refresh_sections() -> void:
	var others: int = _other_rows.get_child_count()
	var goods_count: int = _relevant_rows.get_child_count() + others
	var travellers: int = _traveller_rows.get_child_count()
	_other_toggle.visible = others > 0
	_other_toggle.text = "%s Other goods (%d)" % ["▾" if _other_toggle.button_pressed else "▸", others]
	_other_rows.visible = others > 0 and _other_toggle.button_pressed
	_goods_scroll.visible = goods_count > 0
	%TravellersMargin.visible = travellers > 0
	%TravellersHeading.visible = travellers > 0 and goods_count > 0
	if goods_count == 0:
		%GoodsHeading.text = "Travellers"
	elif _sectioned and _relevant_rows.get_child_count() > 0:
		%GoodsHeading.text = "For this stop"
	else:
		%GoodsHeading.text = "Goods"
	_fit_scroll()


## A ScrollContainer doesn't size itself to its content: give it the goods' height, up to
## MAX_GOODS_HEIGHT, so short lists take no extra room and long ones scroll.
func _fit_scroll() -> void:
	var content: float = (%GoodsBody as Control).get_combined_minimum_size().y
	_goods_scroll.custom_minimum_size.y = minf(content, MAX_GOODS_HEIGHT)


func _show_other() -> void:
	_refresh_sections()
