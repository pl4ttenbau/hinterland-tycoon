@warning_ignore("missing_tool")
@icon("res://assets/icons/icon_play_ui.png")
class_name GameWindow extends Control

var _company: CompanyData
## The session's game clock the clock label follows (Managers.clock), null before a map runs.
var _clock: GameClock

@onready var _cash_panel: PanelContainer = $OuterBottomBar/ButtomBarLaybout/CashPanel
@onready var _cash_label: Label = _cash_panel.get_node("Margin/Cash")
@onready var _clock_panel: PanelContainer = $OuterBottomBar/ButtomBarLaybout/ClockPanel
@onready var _clock_label: Label = _clock_panel.get_node("Margin/Clock")

#region Initialization
func _enter_tree() -> void:
	SignalBus.map_spawned.connect(Callable(self, "_on_scene_spawned"))
	# Each session makes its own clock; follow the new one once the world services are up.
	SignalBus.services_initialized.connect(_follow_clock)


func _ready() -> void:
	_company = CompanyData.current()
	_cash_panel.visible = _company != null
	if _company != null:
		_company.changed.connect(_update_cash)
		_update_cash()
	_follow_clock()


func _update_cash() -> void:
	_cash_label.text = "Cash  %s" % CompanyData.format_cash(_company.cash)


## Show the current session's clock (Managers.clock), leaving the last session's; hide the panel
## while there is none.
func _follow_clock() -> void:
	if is_instance_valid(_clock) and _clock.minute_changed.is_connected(_update_clock):
		_clock.minute_changed.disconnect(_update_clock)
	_clock = Managers.clock
	_clock_panel.visible = is_instance_valid(_clock)
	if not is_instance_valid(_clock):
		return
	_clock.minute_changed.connect(_update_clock)
	_update_clock(_clock.whole_minutes())


func _update_clock(minutes: int) -> void:
	_clock_label.text = GameClock.format(minutes)
#endregion

#region Callbacks
func _on_scene_spawned(_container: WorldMapScene):
	self.visible = true
#endregion
