## Shown at the bottom while the player builds something: what it costs and which keys to press. The BuildPlan says it.
class_name BuildingModeIcon extends MarginContainer

@onready var _cost_label: Label = $BuildDetails/TrackCost
@onready var _hint_label: Label = $BuildDetails/BuildHint


func _ready() -> void:
	SignalBus.ui_mode_switched.connect(_on_ui_mode_switched)


func _on_ui_mode_switched(mode: Enums.UiMode) -> void:
	var plan: BuildPlan = UiState.build_plan if mode == Enums.UiMode.BUILD_STRUCTURE else null
	visible = plan != null
	if plan != null:
		if not plan.changed.is_connected(_show_plan):
			plan.changed.connect(_show_plan)
		_show_plan()


func _show_plan() -> void:
	var plan: BuildPlan = UiState.build_plan
	if plan == null:
		return
	var details: String = plan.details()
	_cost_label.text = plan.caption() if details.is_empty() else "%s\n%s" % [plan.caption(), details]
	_hint_label.text = plan.hint()
