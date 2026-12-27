## Chooses the gameplay actions shown by the reusable radial control.
@warning_ignore("missing_tool")
class_name RadialActionMenu extends Control

signal action_requested(action_name: String)

## C opens the menu and closes it again, for touchpads where a right-click is awkward.
const OPEN_ACTION: StringName = &"circular_menu"
const ICONS := "res://assets/ui/icons/actions/"

@onready var _menu: HinterlandRadialMenu = %RadialMenu


func _ready() -> void:
	UiState.keep_in_cinematic_mode(self)
	mouse_behavior_recursive = MOUSE_BEHAVIOR_ENABLED
	focus_behavior_recursive = FOCUS_BEHAVIOR_ENABLED
	_menu.close_action = OPEN_ACTION
	_menu.set_items(available_actions())
	_menu.item_selected.connect(_on_radial_action_selected)
	_menu.item_hovered.connect(_on_radial_action_hovered)
	_menu.menu_closed.connect(_on_menu_closed)

## Rebuild on opening: vehicle context may have changed since the previous menu.
func available_actions() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	var player := GlobalState.player
	var in_vehicle := is_instance_valid(player) and player.control.is_in_vehicle()
	# Buses, trams and railway trains can drive route plans.
	var in_route_vehicle := in_vehicle and is_instance_valid(player.control.current_route_vehicle())
	if in_vehicle:
		items.append(_item("Leave vehicle", "Enter", "exit_vehicle"))
	elif not GlobalState.trains.filter(is_instance_valid).is_empty():
		items.append(_item("Enter train", "Enter", "enter_vehicle"))
	if in_route_vehicle:
		items.append(_item("Auto-routing", "AutoRoute", "auto_route"))
		if player.control.can_take_controls():
			items.append({
				"title": "Take controls", "id": "TakeControls",
				"texture": preload("res://assets/icons/icon_speedometer_white.png"),
			})
	# Manual drivers on a line can serve stops by hand. Keep the action in reach between stops
	# so its feedback can tell the driver where the doors can be opened.
	if in_route_vehicle and RouteTransferService.is_player_driving(player.control.current_route_vehicle()) \
			and LineAssignment.line_of(player.control.current_route_vehicle()) != null:
		items.append(_item("Open Doors", "OpenDoors", "open_doors"))
	# Put the vehicle the player drives on a line, change it, or take it off (6g, LinePickerDialog).
	if in_route_vehicle:
		items.append(_item("Set line", "SetLine", "set_line"))
	# The vehicle the player sits in, e.g. one that ended up in a river: a do-it-now action.
	if in_vehicle:
		items.append(_item("Scrap vehicle", "ScrapVehicle", "scrap_vehicle"))
	# Placing things (stops, markers, signals, tracks) lives in the Build picker.
	if not in_vehicle and is_instance_valid(Managers.rails):
		var signal_tool: RailSignalTool = Managers.rails.get_node_or_null("RailSignalTool")
		if is_instance_valid(signal_tool) and signal_tool.can_remove_near_player():
			items.append(_item("Remove rail signal", "RemoveRailSignal", "rail_signal_remove"))
		var marker_tool: RailMarkerTool = Managers.rails.get_node_or_null("RailMarkerTool")
		if is_instance_valid(marker_tool) and marker_tool.can_remove_near_player():
			items.append(_item("Remove rail marker", "RemoveRailMarker", "rail_marker_remove"))
	if in_vehicle and TrainCoupling.available(player.control.current_train()):
		items.append({
			"title": "Coupling", "id": "Coupling",
			"texture": preload("res://assets/icons/icon_locomotive_white.png"),
		})
	items.append(_item("Prospect", "Prospect", "prospect"))
	items.append(_item("Build", "Build", "build"))
	items.append(_item("Inventory", "LoadUnload", "inventory"))
	items.append(_item("Company information", "Company", "company_info"))
	items.append(_item("Game menu", "Game Menu", "game_menu"))
	return items

func _item(title: String, id: String, icon: String) -> Dictionary:
	return {"title": title, "id": id, "texture": load(ICONS + icon + ".svg")}

func _menu_center() -> Vector2:
	# The child controls use local coordinates; the gameplay overlay can be offset.
	return get_global_transform_with_canvas().affine_inverse() * (get_viewport_rect().size / 2.0)

func show_label(action_text: String) -> void:
	%HoveredActionOuter.show()
	%HoveredActionLabel.text = action_text
	var hint: PanelContainer = %HoveredActionOuter
	hint.reset_size()
	hint.position = _menu_center() + Vector2(-hint.get_combined_minimum_size().x / 2.0, -205.0)

func hide_label() -> void:
	%HoveredActionLabel.text = ""
	%HoveredActionOuter.hide()

func _input(event: InputEvent) -> void:
	# The control handles release, selection and cancel once the menu is open.
	var right_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed
	# Exact: with Ctrl or Alt held it is another shortcut.
	if not right_click and not event.is_action_pressed(OPEN_ACTION, false, true):
		return
	if _menu.visible or UiState.is_world_input_blocked():
		return
	_menu.set_items(available_actions())
	UiState.block_world_input(self)
	_menu.open_menu(_menu_center())
	get_viewport().set_input_as_handled()

func _on_menu_closed(_menu: Control) -> void:
	UiState.release_world_input(self)
	hide_label()

func _on_radial_action_selected(key: Variant, _position: Variant) -> void:
	UiState.release_world_input(self)
	hide_label()
	# Dispatch after input has unwound; dialogs capture the restored input state.
	action_requested.emit.call_deferred(str(key))

func _on_radial_action_hovered(item: Dictionary) -> void:
	if item.is_empty():
		hide_label()
	else:
		show_label(item.title)

func _exit_tree() -> void:
	UiState.release_world_input(self)
