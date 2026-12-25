## Resolves an action ID against the live session when the circular menu dispatches it.
@icon("res://assets/icons/icon_input_white.png")
class_name ActionHandler extends Node

const ROUTE_DIALOG = preload("res://game/gamescripts/ui/dialogs/route/route_dialog.gd")
const BUILD_PICKER = preload("res://scenes/ui/dialogs/build/build_picker_dialog.tscn")
## Game hours debug key N skips: three hours, so eight presses go round the clock.
const SKIP_HOURS: float = 3.0


func _on_action_triggered(action_name: String) -> bool:
	if action_name.is_empty() or UiState.current_diag != null or UiState.movement_blocked:
		return false
	# Availability can change while the menu is open. Feature entry points validate again.
	match action_name:
		"Game Menu":
			return _open_dialog("res://scenes/ui/dialogs/game_menu/game_menu_dialog.tscn")
		"Company":
			return _open_dialog(CompanyInfoDialog.SCENE_PATH)
		"AutoRoute":
			return _open_route_dialog()
		"TakeControls":
			var player := GlobalState.player
			return is_instance_valid(player) and player.control.take_controls()
		"OpenDoors":
			return _open_doors()
		"SetLine":
			return _open_line_picker()
		"Coupling":
			return _open_coupling_dialog()
		"ScrapVehicle":
			return _confirm_scrap()
		"Prospect":
			return Prospecting.open_at_player()
		"Build":
			return _open_build_picker()
		"RemoveRailSignal":
			return _remove_rail_signal()
		"RemoveRailMarker":
			return _remove_rail_marker()

	# Enter, Spawn and Inventory use the BaseAction children in GameSession.
	for child: Node in get_children():
		if child is BaseAction and child.key == action_name:
			child.on_trigger()
			return true
	return false


## C opens the company dialog, L the line list, V the vehicle list, M the world (towns, industries).
## New lists become tabs there instead of taking another key. Screens are reached by keys (later a Tab menu),
## not by new radial-menu entries: the ring is for what the player can do right here and now.
## P pauses the world or lets it run (WorldPause), also with a dialog open.
## N (debug builds only) jumps the clock SKIP_HOURS ahead, to see the sky at evening or night
## without waiting (sky plan 2b); in an exported release game it does nothing.
func _unhandled_key_input(event: InputEvent) -> void:
	if UiState.is_world_input_blocked():
		return
	if event.is_action_pressed(&"pause_world"):
		WorldPause.toggle(get_tree())
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"skip_time") and OS.is_debug_build() and is_instance_valid(Managers.clock):
		Managers.clock.skip_minutes(SKIP_HOURS * 60.0)
		get_viewport().set_input_as_handled()
		return
	if UiState.current_diag != null:
		return
	if event.is_action_pressed(&"company_info"):
		_open_dialog(CompanyInfoDialog.SCENE_PATH)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"show_lines"):
		get_tree().root.add_child(LinesDialog.create())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"show_vehicles"):
		get_tree().root.add_child(VehiclesDialog.create())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"show_world"):
		get_tree().root.add_child(WorldDialog.create())
		get_viewport().set_input_as_handled()


## Open the doors of the line vehicle the player drives (lines plan 6f): passengers get off and on at
## the line stop in reach, and a note above the vehicle says how many, or why nobody could.
func _open_doors() -> bool:
	var player := GlobalState.player
	if not is_instance_valid(player) or not player.control.is_in_vehicle():
		return false
	var vehicle: Node = player.control.current_route_vehicle()
	if not RouteTransferService.is_player_driving(vehicle):
		return false
	var result: PassengerServiceResult = HandStopService.serve(vehicle)
	HandStopService.tell(vehicle, HandStopService.summary(result), not result.error.is_empty())
	return true


## Choose the line the vehicle the player drives runs on, or take it off its line (lines plan 6g).
func _open_line_picker() -> bool:
	var player := GlobalState.player
	if not is_instance_valid(player):
		return false
	var vehicle: Node = player.control.current_route_vehicle()
	if not is_instance_valid(vehicle):
		return false
	get_tree().root.add_child(LinePickerDialog.create(vehicle))
	return true


## Ask before scrapping the vehicle the player sits in; VehicleScrapper puts them out first.
func _confirm_scrap() -> bool:
	var player := GlobalState.player
	if not is_instance_valid(player) or not player.control.is_in_vehicle():
		return false
	var vehicle: Node = player.control.current_road_vehicle()
	if not is_instance_valid(vehicle):
		vehicle = player.control.current_train()
	var label: String = StopEraser.vehicle_name(vehicle)
	var dialog := MessageConfirmDialog.create("Scrap %s?" % label,
		"%s is gone for good: there is no money back, and cargo and passengers on board are lost. You get out next to it." % label,
		"Scrap", VehicleScrapper.scrap.bind(vehicle), true)
	get_tree().root.add_child(dialog)
	return true


func _open_dialog(scene_path: String) -> bool:
	var scene := load(scene_path) as PackedScene
	get_tree().root.add_child(scene.instantiate())
	return true


## Build is the one placement action: the picker lists industries and placement
## tools, and whatever is chosen starts once the picker has left the tree and released world input.
func _open_build_picker() -> bool:
	var picker := BUILD_PICKER.instantiate() as GameDialog
	picker.closed.connect(_on_build_picker_closed.bind(picker), CONNECT_ONE_SHOT)
	get_tree().root.add_child(picker)
	return true


func _on_build_picker_closed(result: Variant, picker: GameDialog) -> void:
	if result is BuildChoice:
		picker.tree_exited.connect(_start_build_choice.bind(result), CONNECT_ONE_SHOT | CONNECT_DEFERRED)


func _start_build_choice(choice: BuildChoice) -> void:
	if choice.is_tool():
		BuildTools.start(choice.tool)
	elif choice.definition is StationFacilityType:
		FacilityPlacement.start(GlobalState.world_container, choice)
	else:
		MinePlacement.start(GlobalState.world_container, choice)


## The route plan dialog of the bus or tram the player sits in.
func _open_route_dialog() -> bool:
	var player := GlobalState.player
	if not is_instance_valid(player):
		return false
	var vehicle := player.control.current_route_vehicle()
	if not is_instance_valid(vehicle):
		return false
	get_tree().root.add_child(ROUTE_DIALOG.create(vehicle))
	return true


func _open_coupling_dialog() -> bool:
	var player := GlobalState.player
	if not is_instance_valid(player):
		return false
	var train := player.control.current_train()
	if not TrainCoupling.available(train):
		return false
	get_tree().root.add_child(TrainCouplingDialog.create(train.locomotive))
	return true


func _remove_rail_signal() -> bool:
	if not is_instance_valid(Managers.rails):
		return false
	var tool := Managers.rails.get_node_or_null("RailSignalTool") as RailSignalTool
	return is_instance_valid(tool) and tool.remove_near_player()


func _remove_rail_marker() -> bool:
	if not is_instance_valid(Managers.rails):
		return false
	var tool := Managers.rails.get_node_or_null("RailMarkerTool") as RailMarkerTool
	return is_instance_valid(tool) and tool.remove_near_player()
