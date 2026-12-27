@warning_ignore("missing_tool")
@icon("res://assets/icons/icon_play_ui.png")
class_name GameWindow extends Control

var _company: CompanyData
## The session's game clock the clock label follows (Managers.clock), null before a map runs.
var _clock: GameClock
## Redraws the clock label, taking (and ignoring) one argument: listens to _clock.minute_changed (kept
## to leave that clock again) and SignalBus.world_pause_changed.
var _on_minute: Callable = _update_clock.unbind(1)

@onready var _cash_panel: PanelContainer = $OuterBottomBar/ButtomBarLaybout/CashPanel
@onready var _cash_label: Label = _cash_panel.get_node("Margin/Cash")
@onready var _clock_panel: PanelContainer = $OuterBottomBar/ButtomBarLaybout/ClockPanel
@onready var _clock_label: Label = _clock_panel.get_node("Margin/Clock")

#region Initialization
func _enter_tree() -> void:
	SignalBus.map_spawned.connect(Callable(self, "_on_scene_spawned"))
	# Each session makes its own clock; follow the new one once the world services are up.
	SignalBus.services_initialized.connect(_follow_clock)
	if not SignalBus.world_pause_changed.is_connected(_on_minute):
		SignalBus.world_pause_changed.connect(_on_minute)


func _ready() -> void:
	# Canvas culling checks ancestors too. Only the wheel's branch shares this layer.
	visibility_layer |= UiState.CINEMATIC_CANVAS_LAYER
	SignalBus.cinematic_mode_changed.connect(_on_cinematic_mode_changed)
	_on_cinematic_mode_changed(UiState.cinematic_mode)
	_company = CompanyData.current()
	_cash_panel.visible = _company != null
	if _company != null:
		_company.changed.connect(_update_cash)
		_update_cash()
	_follow_clock()


func _on_cinematic_mode_changed(enabled: bool) -> void:
	# Render culling alone does not stop invisible controls receiving clicks or focus.
	mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED if enabled else MOUSE_BEHAVIOR_INHERITED
	focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED if enabled else FOCUS_BEHAVIOR_INHERITED


func _update_cash() -> void:
	_cash_label.text = "Cash  %s" % DecimalStringHelper.money(_company.cash)


## Show the current session's clock (Managers.clock), leaving the last session's; hide the panel
## while there is none.
func _follow_clock() -> void:
	if is_instance_valid(_clock) and _clock.minute_changed.is_connected(_on_minute):
		_clock.minute_changed.disconnect(_on_minute)
	_clock = Managers.clock
	_clock_panel.visible = is_instance_valid(_clock)
	if not is_instance_valid(_clock):
		return
	_clock.minute_changed.connect(_on_minute)
	_update_clock()


## The clock's time, and "paused" behind it while the world is paused.
func _update_clock() -> void:
	if not is_instance_valid(_clock) or not is_inside_tree():
		return
	_clock_label.text = _clock.label()
	if WorldPause.is_paused(get_tree()):
		_clock_label.text += "  ‖ paused"
#endregion

#region Callbacks
func _on_scene_spawned(_container: WorldMapScene):
	self.visible = true
#endregion
