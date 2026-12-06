## One direction of what a vehicle does at a stop: what it unloads, or what it loads (`kind`). The
## logic behind one column of the StopGoodsTable, with no layout of its own:
##
## - Each offered good has one LampKey in this column (add_key(), given by the table's rows); a lit
##   amber lamp means ticked.
## - While a passenger good (passenger, tourist, soldier) is ticked, the column's StopTargetsLine
##   shows where those passengers go: "↑ Going to: Knieper, Hauptbahnhof +2" and a Choose… button
##   that opens a StationPickerDialog. Passenger actions need destinations (RouteAction.validate()).
##
## Reads and writes RouteActions, nothing else: show_actions() takes a stop's actions and ticks the
## ones of this column's kind merged into one, to_action() hands back that one action (null when
## nothing is ticked). It knows nothing about route points, rows or the dialog around it, so the
## table can lay the keys out however it likes (sections, scrolling) without touching this class.
class_name StopTransferColumn extends RefCounted

## Any key or destination ticked or unticked.
signal changed()

## How many destination names the summary line spells out before it says "+N".
const SUMMARY_NAMES := 2

## Unload or load: decides the wording and the kind of the action it builds.
var kind: RouteAction.Kind = RouteAction.Kind.UNLOAD

## Good key -> its key in this column, in the order the table offers the goods.
var _keys: Dictionary[StringName, LampKey] = {}
## Destination interchange number -> label, offered for passengers.
var _destinations: Dictionary[int, String] = {}
## The chosen passenger destinations, in _destinations order.
var _targets: Array[int] = []
var _catalog: Dictionary = {}
## The destinations line this column shows and hides; null works too (e.g. pure logic tests).
var _line: StopTargetsLine


func _init(of_kind: RouteAction.Kind, targets_line: StopTargetsLine = null) -> void:
	kind = of_kind
	_line = targets_line
	if _line != null:
		_line.choose_requested.connect(choose_targets)


## Forget all keys and ticks, and offer `destinations` for passengers (interchange number -> label).
## The table calls this before it adds the keys of a new set of goods.
func reset(destinations: Dictionary[int, String], catalog: Dictionary = GameTypes.resource_types) -> void:
	_keys.clear()
	_destinations = destinations
	_catalog = catalog
	_set_targets([])
	_refresh_passengers()


## Make `key` the toggle for `good` in this column.
func add_key(good: StringName, key: LampKey) -> void:
	_keys[good] = key
	key.toggled.connect(_on_key_toggled.unbind(1))


## The goods this column offers, in order.
func offered() -> Array[StringName]:
	var goods_offered: Array[StringName] = []
	goods_offered.assign(_keys.keys())
	return goods_offered


## Whether `good` is offered here.
func has_good(good: StringName) -> bool:
	return _keys.has(good)


## The key of `good` in this column, or null when it isn't offered.
func key_for(good: StringName) -> LampKey:
	return _keys.get(good)


## Tick what `actions` of this column's kind name, merged (see merge()). `stops` resolve old stop
## targets to interchanges.
func show_actions(actions: Array[RouteAction], stops: Dictionary = {}) -> void:
	var merged: Dictionary = merge(actions, kind, stops)
	for good: StringName in _keys:
		_keys[good].set_on(merged.goods.has(good))
	_set_targets(merged.targets)
	_refresh_passengers()


## Tick exactly `goods` (others unticked), e.g. to start from what AUTO would do.
func show_goods(goods_shown: Array[StringName]) -> void:
	for good: StringName in _keys:
		_keys[good].set_on(goods_shown.has(good))
	_refresh_passengers()


## The ticked goods, in the keys' order.
func goods() -> Array[StringName]:
	var ticked: Array[StringName] = []
	for good: StringName in _keys:
		if _keys[good].button_pressed:
			ticked.append(good)
	return ticked


## The ticked passenger destinations (only meaningful while a passenger good is ticked).
func targets() -> Array[int]:
	var none: Array[int] = []
	return _targets.duplicate() if _any_passengers() else none


## The one action this column stands for, or null when nothing is ticked.
func to_action() -> RouteAction:
	var ticked: Array[StringName] = goods()
	if ticked.is_empty():
		return null
	var action := RouteAction.new()
	action.kind = kind
	action.goods = ticked
	action.passenger_interchange_targets = targets()
	return action


## All `actions` of `kind` as one: {"goods": Array[StringName], "targets": Array[int]}, each in order
## of first mention. Old plans may hold several actions of a kind; the column shows one.
static func merge(actions: Array[RouteAction], of_kind: RouteAction.Kind, stops: Dictionary = {}) -> Dictionary:
	var goods_found: Array[StringName] = []
	var targets_found: Array[int] = []
	for action: RouteAction in actions:
		if action == null or action.kind != of_kind:
			continue
		for good: StringName in action.goods:
			if not goods_found.has(good):
				goods_found.append(good)
		for target: int in action.destination_ids(stops):
			if not targets_found.has(target):
				targets_found.append(target)
	return {"goods": goods_found, "targets": targets_found}


## Open the station picker on top of everything; its result replaces the choice.
func choose_targets() -> StationPickerDialog:
	var heading: String = "Passengers getting off, going to" if kind == RouteAction.Kind.UNLOAD else "Passengers getting on, going to"
	var picker := StationPickerDialog.create(_destinations, _targets, heading)
	picker.closed.connect(_on_targets_chosen)
	(Engine.get_main_loop() as SceneTree).root.add_child(picker)
	return picker


## The text of the destinations line: "↑ Going to: Knieper, Hauptbahnhof +2".
func summary() -> String:
	var names: Array[String] = []
	for num: int in _targets:
		names.append(_destinations[num])
	var mark: String = StopServicePresentation.UNLOAD_MARK if kind == RouteAction.Kind.UNLOAD else StopServicePresentation.LOAD_MARK
	return "%s Going to: %s" % [mark, targets_summary(names, _destinations.size())]


## "no station chosen yet", "all 7 stations", "Knieper" or "Knieper, Hauptbahnhof +2": short enough
## for one line, the picker shows the full list.
static func targets_summary(names: Array[String], total: int) -> String:
	if names.is_empty():
		return "no station chosen yet"
	if names.size() == total and total > 1:
		return "all %d stations" % total
	var shown: String = ", ".join(names.slice(0, SUMMARY_NAMES))
	return shown if names.size() <= SUMMARY_NAMES else "%s +%d" % [shown, names.size() - SUMMARY_NAMES]


## The picker's result: the chosen numbers, or null when it was cancelled.
func _on_targets_chosen(result: Variant) -> void:
	if result is Array:
		_set_targets(result)
		changed.emit()


## Keep only known destinations, in their order, and update the line.
func _set_targets(chosen: Array) -> void:
	_targets.clear()
	for num: int in _destinations:
		if chosen.has(num):
			_targets.append(num)
	if _line != null:
		_line.show_summary(summary())


func _on_key_toggled() -> void:
	_refresh_passengers()
	changed.emit()


## Whether a passenger good is ticked in this column.
func _any_passengers() -> bool:
	for good: StringName in _keys:
		var type: BaseGoodsType = _catalog.get(good)
		if _keys[good].button_pressed and type != null and type.is_passenger():
			return true
	return false


## The destinations line shows while a passenger good is ticked.
func _refresh_passengers() -> void:
	if _line != null:
		_line.visible = _any_passengers()
