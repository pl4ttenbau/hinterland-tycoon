## Something the player has placed but not built yet. While it is in the tree the game is in building mode: the player walks
## around as usual and can look at the place from all sides. R or the mouse wheel turns it, Enter builds it, Esc throws it
## away. BuildingModeIcon shows what it is, the price and the keys.
##
## There is only one plan at a time: adding another one replaces it, and so does any other building mode.
##
## To plan something new: extend this, override caption(), turn() and build(), and add the preview as a child. Nothing is paid or
## registered before build(). Used by StopAim and PlannedStop, and by PlannedTrack through PlannedLine.
@icon("res://assets/icons/nodes_3d/icon_deco.svg")
class_name BuildPlan extends Node3D

## It could not be built, and why. The plan stays, so the player can try again or discard it.
signal rejected(reason: String)
## Its caption, details or hint are different now.
@warning_ignore("unused_signal")
signal changed


func _enter_tree() -> void:
	if is_instance_valid(UiState.build_plan) and UiState.build_plan != self:
		UiState.build_plan.discard()
	UiState.build_plan = self
	UiState.ui_mode = Enums.UiMode.BUILD_STRUCTURE
	# Told before this plan listens itself.
	SignalBus.ui_mode_switched.emit(Enums.UiMode.BUILD_STRUCTURE)
	SignalBus.ui_mode_switched.connect(_on_ui_mode_switched)


func _exit_tree() -> void:
	SignalBus.ui_mode_switched.disconnect(_on_ui_mode_switched)
	# Still active: the map is being unloaded, there was no Enter or Esc.
	if UiState.build_plan == self:
		UiState.build_plan = null
		UiState.ui_mode = Enums.UiMode.WALKING


func _input(event: InputEvent) -> void:
	if UiState.build_plan != self or UiState.is_world_input_blocked():
		return
	if event.is_action_pressed(&"ui_enter"):
		get_viewport().set_input_as_handled()
		confirm()
	elif event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		cancel()
	elif event.is_action_pressed(&"undo_point"):
		get_viewport().set_input_as_handled()
		undo()
	elif event.is_action_pressed(&"turn_building"):
		get_viewport().set_input_as_handled()
		turn(1)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		get_viewport().set_input_as_handled()
		turn(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)


## Override: what is planned and what it costs, e.g. "Shelter · 5,000 DM".
func caption() -> String:
	return ""


## Override: what else the player should know about this place, or "". Shown between caption and keys.
func details() -> String:
	return ""


## The keys, shown below the caption.
func hint() -> String:
	return "Enter to build · R or mouse wheel to turn · Esc to discard"


## Override: whether clicks in the world belong to this plan. Then houses and other buttons don't react to them.
func wants_clicks() -> bool:
	return false


## Override: the player clicked the terrain there.
func on_terrain_clicked(_clicked: Vector3) -> void:
	pass


## Override: the player clicked an existing road there. Returns whether the plan does something with that.
func on_road_clicked(_clicked: Vector3) -> bool:
	return false


## Override: turn it by one step, +1 or -1. What a step is depends on the plan.
func turn(_step: int) -> void:
	pass


## Backspace. Override to take back the last thing that was drawn.
func undo() -> void:
	pass


## Override: build it and pay for it. Returns why it isn't possible, or "".
func build() -> String:
	return ""


## Builds it and leaves building mode, or says why not and stays.
func confirm() -> void:
	var problem: String = build()
	if problem.is_empty():
		discard()
	else:
		rejected.emit(problem)


## Esc. Override to take back a single step first.
func cancel() -> void:
	discard()


## Removes the plan and leaves building mode. What build() has built stays.
func discard() -> void:
	if UiState.build_plan != self:
		return
	UiState.build_plan = null
	UiState.ui_mode = Enums.UiMode.WALKING
	hide()
	SignalBus.ui_mode_switched.emit(Enums.UiMode.WALKING)
	queue_free()


## Another building mode has started, which replaces this plan. That mode has set UiState already.
func _on_ui_mode_switched(mode: Enums.UiMode) -> void:
	if UiState.build_plan == self and mode != Enums.UiMode.BUILD_STRUCTURE:
		UiState.build_plan = null
		hide()
		queue_free()
