## What a vehicle unloads and loads at a stop, as one table: a row per good (StopGoodsRow) with an
## Unload and a Load key, and under it one destinations line per direction for passengers
## (StopTargetsLine). Replaces two stacked panels of wrapping keys, which got crowded for vehicles
## that may carry many goods (a line without vehicles offers all of them).
##
##                        ↓ Unload   ↑ Load
##   🌾 Grains              [■]        [ ]
##   🍞 Bread               [ ]        [■]
##   ↑ Going to: Knieper +2         [Choose…]
##
## The logic of each direction is a StopTransferColumn; this class only builds the rows, hands each
## column its keys and puts the actions of both together. So the layout (sections, scrolling) can
## change here without touching what gets ticked or saved.
class_name StopGoodsTable extends VBoxContainer

## Any key or destination ticked or unticked, in either direction.
signal changed()

var _unload: StopTransferColumn
var _load: StopTransferColumn
## Good key -> its row.
var _rows: Dictionary[StringName, StopGoodsRow] = {}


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


## Offer the goods a vehicle with `capacity` carries (all goods when unknown) and `destinations` for
## passengers (interchange number -> label). Clears any ticks.
func setup(capacity: GoodsCapacity, destinations: Dictionary[int, String], catalog: Dictionary = GameTypes.resource_types) -> void:
	for old_row: StopGoodsRow in _rows.values():
		old_row.free()
	_rows.clear()
	for direction: StopTransferColumn in columns():
		direction.reset(destinations, catalog)
	var keys: Array = catalog.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	for key: Variant in keys:
		var type: BaseGoodsType = catalog[key]
		if capacity != null and type.res_cat != capacity.goods_cat:
			continue
		var new_row := StopGoodsRow.create(type)
		%Rows.add_child(new_row)
		_rows[type.key] = new_row
		for direction: StopTransferColumn in columns():
			direction.add_key(type.key, new_row.key_for(direction.kind))
	%NoGoods.visible = _rows.is_empty()
	%Heading.visible = not _rows.is_empty()


## Tick what `actions` say, each direction its own (see StopTransferColumn.merge()).
func show_actions(actions: Array[RouteAction], stops: Dictionary = {}) -> void:
	for direction: StopTransferColumn in columns():
		direction.show_actions(actions, stops)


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
