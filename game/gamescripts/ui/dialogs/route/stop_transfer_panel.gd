## One half of what a vehicle does at a stop: what it unloads, or what it loads (`kind`, set per
## instance in the scene). The stop service dialog stacks two of these, Unload above Load.
##
## - Goods are checkbox chips that wrap to the panel's width. Only goods the vehicle can carry are
##   offered (setup()), so a tanker sees liquids, a bus passengers.
## - Ticking a passenger good opens an inline StationChecklist for the passengers' destinations,
##   which passenger actions need (RouteAction.validate()).
##
## Reads and writes RouteActions, nothing else: show_actions() takes a stop's actions and shows the
## ones of this panel's kind merged into one, to_action() hands back that one action (null when
## nothing is ticked). It knows nothing about route points or the dialog around it.
class_name StopTransferPanel extends VBoxContainer

## Any chip or destination ticked or unticked.
signal changed()

## Unload or load: decides the title, the wording and the kind of the action it builds.
@export var kind: RouteAction.Kind = RouteAction.Kind.UNLOAD

## Good key -> its chip.
var _chips: Dictionary[StringName, CheckBox] = {}
## Destination interchange number -> label, offered for passengers.
var _destinations: Dictionary[int, String] = {}
var _catalog: Dictionary = {}

@onready var _goods: HFlowContainer = %Goods
@onready var _passengers: VBoxContainer = %Passengers
@onready var _targets: StationChecklist = %Targets


func _ready() -> void:
	%Title.text = "Unload" if kind == RouteAction.Kind.UNLOAD else "Load"
	%PassengersHeading.text = "Passengers getting off here, going to:" if kind == RouteAction.Kind.UNLOAD else "Passengers getting on, going to:"
	_targets.selection_changed.connect(changed.emit)
	_passengers.visible = false


## Offer the goods a vehicle with `capacity` carries (all goods when unknown) and `destinations` for
## passengers (interchange number -> label). Clears any ticks.
func setup(capacity: GoodsCapacity, destinations: Dictionary[int, String], catalog: Dictionary = GameTypes.resource_types) -> void:
	_destinations = destinations
	_catalog = catalog
	for chip: Node in _goods.get_children():
		chip.free()
	_chips.clear()
	var keys: Array = catalog.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	for key: Variant in keys:
		var good: BaseGoodsType = catalog[key]
		if capacity != null and good.res_cat != capacity.goods_cat:
			continue
		var chip := CheckBox.new()
		chip.text = good.get_display_text()
		chip.icon = InventoryPresentation.icon(good.key)
		chip.add_theme_constant_override("icon_max_width", 20)
		chip.toggled.connect(_on_chip_toggled.unbind(1))
		_goods.add_child(chip)
		_chips[good.key] = chip
	%NoGoods.visible = _chips.is_empty()
	_targets.set_choices(_destinations, [])
	_refresh_passengers()


## Tick what `actions` of this panel's kind name, merged (see merge()). `stops` resolve old stop
## targets to interchanges.
func show_actions(actions: Array[RouteAction], stops: Dictionary = {}) -> void:
	var merged: Dictionary = merge(actions, kind, stops)
	for key: StringName in _chips:
		_chips[key].set_pressed_no_signal(merged.goods.has(key))
	_targets.set_choices(_destinations, merged.targets)
	_refresh_passengers()


## Tick exactly `goods` (others unticked), e.g. to start from what AUTO would do.
func show_goods(goods: Array[StringName]) -> void:
	for key: StringName in _chips:
		_chips[key].set_pressed_no_signal(goods.has(key))
	_refresh_passengers()


## The ticked goods, in the chips' order.
func goods() -> Array[StringName]:
	var ticked: Array[StringName] = []
	for key: StringName in _chips:
		if _chips[key].button_pressed:
			ticked.append(key)
	return ticked


## The ticked passenger destinations (only meaningful while a passenger good is ticked).
func targets() -> Array[int]:
	var none: Array[int] = []
	return _targets.selected() if _passengers.visible else none


## The one action this panel stands for, or null when nothing is ticked.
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
## of first mention. Old plans may hold several actions of a kind; the panel shows one.
static func merge(actions: Array[RouteAction], of_kind: RouteAction.Kind, stops: Dictionary = {}) -> Dictionary:
	var goods_found: Array[StringName] = []
	var targets_found: Array[int] = []
	for action: RouteAction in actions:
		if action == null or action.kind != of_kind:
			continue
		for key: StringName in action.goods:
			if not goods_found.has(key):
				goods_found.append(key)
		for target: int in action.destination_ids(stops):
			if not targets_found.has(target):
				targets_found.append(target)
	return {"goods": goods_found, "targets": targets_found}


func _on_chip_toggled() -> void:
	_refresh_passengers()
	changed.emit()


## The destinations list shows while a passenger good is ticked.
func _refresh_passengers() -> void:
	var any_passengers: bool = false
	for key: StringName in _chips:
		var good: BaseGoodsType = _catalog.get(key)
		if _chips[key].button_pressed and good != null and good.is_passenger():
			any_passengers = true
	_passengers.visible = any_passengers
