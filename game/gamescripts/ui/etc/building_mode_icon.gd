## Shown at the bottom while the player builds something: what it costs and which keys to press. Track building has fixed
## texts; for everything else the BuildPlan says it.
class_name BuildingModeIcon extends MarginContainer

@onready var _cost_label: Label = $BuildDetails/TrackCost
@onready var _hint_label: Label = $BuildDetails/BuildHint
## The hint for track building, as written in the scene.
@onready var _track_hint: String = _hint_label.text


func _ready() -> void:
	SignalBus.ui_mode_switched.connect(_on_ui_mode_switched)


func _on_ui_mode_switched(mode: Enums.UiMode) -> void:
	var plan: BuildPlan = UiState.build_plan if mode == Enums.UiMode.BUILD_STRUCTURE else null
	visible = mode == Enums.UiMode.BUILD_INFR or plan != null
	if plan != null:
		if not plan.changed.is_connected(_show_plan):
			plan.changed.connect(_show_plan)
		_show_plan()
	elif visible:
		_cost_label.text = "%s per track segment" % DecimalStringHelper.money(CompanyData.TRACK_SEGMENT_COST)
		_hint_label.text = _track_hint


func _show_plan() -> void:
	var plan: BuildPlan = UiState.build_plan
	if plan == null:
		return
	var details: String = plan.details()
	_cost_label.text = plan.caption() if details.is_empty() else "%s\n%s" % [plan.caption(), details]
	_hint_label.text = plan.hint()
