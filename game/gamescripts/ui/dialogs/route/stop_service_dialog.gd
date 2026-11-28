## How a vehicle serves one stop of its route, set in one go: the mode (Auto, Custom or Pass
## through, EnumStopService) and, for Custom, what it unloads and loads and whether it serves
## passengers automatically. Replaces adding actions one by one on a tab of the route dialog.
##
## Top to bottom:
## - the mode, on a cab-style LampSelector: green lamp Auto, amber Custom, pale Pass through;
## - "Auto would do: …", always visible: the game's guess (StopServiceRules), so the player can
##   check it and needs Custom only where it is wrong. Switching an untouched stop to Custom starts
##   from that guess;
## - for Custom: the passenger checkbox, then an Unload and a Load StopTransferPanel, stacked in the
##   order they run.
##
## Works on a copy of the route point and hands it back: closed(result) carries the edited
## RoutePoint on Save and null on Cancel or Escape. The caller puts it into its plan, so the dialog
## never touches a plan itself.
class_name StopServiceDialog extends ConfirmDialog

const SCENE_PATH = "res://scenes/ui/dialogs/route/stop_service_dialog.tscn"

## The plan the point belongs to, read only: AUTO looks at the points after this one.
var _plan: RoutePlan
var _index: int
## A copy of plan.points[index]; the panels' state is written into a further copy on Save.
var _point: RoutePoint
var _stops: Dictionary
var _capacity: GoodsCapacity
## Whether the Custom part holds something already (the point's own actions, or an earlier switch
## to Custom). Until then, choosing Custom fills it from the Auto guess.
var _custom_filled: bool = false

@onready var _mode: LampSelector = %Mode
@onready var _unload: StopTransferPanel = %Unload
@onready var _load: StopTransferPanel = %Load

## Lamp colour of Pass through: the green lamp, washed out to a pale white-blue, so each mode has its
## own light.
const PASS_THROUGH_TINT := Color(0.75, 0.88, 1.0)


## Edit point `index` of `plan` for a vehicle carrying `capacity` (null if unknown). `heading` names
## the stop; by default its name.
static func create(plan: RoutePlan, index: int, stops: Dictionary, capacity: GoodsCapacity, heading: String = "") -> StopServiceDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as StopServiceDialog
	dialog._plan = plan
	dialog._index = index
	dialog._point = plan.points[index].duplicate(true)
	dialog._stops = stops
	dialog._capacity = capacity
	dialog.title_text = heading if not heading.is_empty() else dialog._point.display_name(stops)
	return dialog


func _ready() -> void:
	# 1. Wiring. Save (OK) is wired by ConfirmDialog, Cancel by GameDialog.
	_mode.selected.connect(_on_mode_selected.unbind(1))
	# 2. Content.
	_mode.add_option(EnumStopService.AUTO, "Auto", "A",
		"The game works out what to load and unload here.", LampSelector.LAMP_GREEN)
	_mode.add_option(EnumStopService.CUSTOM, "Custom", "C",
		"You choose what to load and unload here.", LampSelector.LAMP_AMBER)
	_mode.add_option(EnumStopService.PASS_THROUGH, "Pass", "P",
		"Drive past this stop without stopping.", LampSelector.LAMP_GREEN, PASS_THROUGH_TINT)
	var destinations: Dictionary[int, String] = {}
	var available: Dictionary[int, InterchangeData] = RouteAction.available_destinations(_stops)
	for id: int in available:
		destinations[id] = available[id].display_name()
	for panel: StopTransferPanel in [_unload, _load]:
		panel.setup(_capacity, destinations)
		panel.show_actions(_point.actions, _stops)
	# Automatic passenger service only makes sense for vehicles that may carry passengers.
	%ServePassengers.visible = _capacity == null or _capacity.goods_cat == BaseGoodsType.ResourceCategory.PASSENGER
	%ServePassengers.set_pressed_no_signal(_point.serve_passengers)
	%AutoPreview.text = "Auto would do: %s" % StopServicePresentation.summary(_auto_service())
	_custom_filled = not _point.actions.is_empty() or _point.serve_passengers
	_select_mode(_point.service)
	_refresh()


## The chosen mode. With _select_mode() the only place that touches the mode control.
func mode() -> StringName:
	var chosen: StringName = _mode.selected_key()
	return chosen if not chosen.is_empty() else EnumStopService.CUSTOM


func _select_mode(chosen: StringName) -> void:
	_mode.select(chosen)


func _on_mode_selected() -> void:
	if mode() == EnumStopService.CUSTOM and not _custom_filled:
		_fill_from_auto()
	_refresh()


## Start Custom from the Auto guess, so the player only changes what's wrong with it.
func _fill_from_auto() -> void:
	var guess: StopServiceRules.Service = _auto_service()
	_unload.show_actions(guess.actions, _stops)
	_load.show_actions(guess.actions, _stops)
	%ServePassengers.set_pressed_no_signal(guess.serve_passengers)
	_custom_filled = true


func _refresh() -> void:
	%CustomScroll.visible = mode() == EnumStopService.CUSTOM
	%PassThroughHint.visible = mode() == EnumStopService.PASS_THROUGH


func _auto_service() -> StopServiceRules.Service:
	return StopServicePresentation.auto_service(_plan, _index, _stops, _capacity)


## Save: the edited copy of the point, after checking the Custom setup the way the route checks it
## on start (RoutePlan.validate_point_service()). The panels' state is kept in any mode, so
## switching back to Custom later finds it again.
func submit() -> String:
	var edited: RoutePoint = _point.duplicate(true)
	edited.service = mode()
	var actions: Array[RouteAction] = []
	for panel: StopTransferPanel in [_unload, _load]:
		var action: RouteAction = panel.to_action()
		if action != null:
			actions.append(action)
	edited.actions = actions
	edited.serve_passengers = %ServePassengers.button_pressed
	var error: String = RoutePlan.validate_point_service(edited, _stops, GameTypes.resource_types, _capacity)
	if not error.is_empty():
		return error
	close_with(edited)
	return ""
