## Owns the current vehicle and transfers camera, input and collision ownership.
@icon("res://assets/icons/nodes_3d/icon_player_control.svg")
class_name PlayerControl extends Node

signal vehicle_changed(vehicle: Node3D)
signal camera_changed(camera: Camera3D)

@export var avatar: PlayerAvatar

var _vehicle: Node3D
var _vehicle_camera: Camera3D
var _walking_collision_layer: int
var _walking_collision_mask: int


func current_train() -> Train3D:
	return _vehicle as Train3D


func current_road_vehicle() -> RoadVehicle3D:
	return _vehicle as RoadVehicle3D


## The vehicle the player sits in, if it can drive a route plan: a road vehicle (RoadPlanExecutor),
## a tram (TramPlanExecutor) or a railway train (TrainPlanExecutor, train routing step 5). Null
## otherwise.
func current_route_vehicle() -> Node3D:
	if is_instance_valid(current_road_vehicle()):
		return current_road_vehicle()
	var train := current_train()
	if is_instance_valid(train):
		return train
	return null


func is_in_vehicle() -> bool:
	return is_instance_valid(_vehicle)


func active_camera() -> Camera3D:
	return _vehicle_camera if is_instance_valid(_vehicle_camera) else avatar.walking_camera


func interaction_anchor() -> Node3D:
	if is_instance_valid(current_road_vehicle()):
		return current_road_vehicle()
	return active_camera()


## Whether `vehicle` (a RoadVehicle3D or Train3D) belongs to the player's company. The player can't drive or ride in
## anything else, nobody's vehicles included (user, 2026-12-25).
func owns(vehicle: Node3D) -> bool:
	if not is_instance_valid(vehicle) or not is_instance_valid(avatar):
		return false
	var whose := vehicle.get(&"owned_by") as OwnerData
	return whose != null and whose == avatar.company.as_owner


## The player clicked `vehicle` (a RoadVehicle3D or a RailVehicle3D) in the world: they get into their own, and see whose
## it is for any other (VehicleInfoDialog). Returns whether the click did something.
func click_vehicle(vehicle: Node3D) -> bool:
	var whole: Node3D = vehicle.train3d if vehicle is RailVehicle3D else vehicle
	if not is_instance_valid(whole):
		return false
	return enter_vehicle(vehicle) if owns(whole) else GameDialog.open(VehicleInfoDialog.create(whole))


func enter_vehicle(vehicle: Node3D) -> bool:
	if vehicle is RoadVehicle3D:
		return enter_road_vehicle(vehicle)
	if vehicle is RailVehicle3D:
		return enter_train(vehicle.train3d)
	return false


func enter_train(train: Train3D) -> bool:
	if not is_instance_valid(train) or not is_instance_valid(train.locomotive):
		return false
	return _board(train, train.get_cam())


func enter_road_vehicle(vehicle: RoadVehicle3D) -> bool:
	if not is_instance_valid(vehicle):
		return false
	return _board(vehicle, vehicle.camera)


func _board(vehicle: Node3D, camera: Camera3D) -> bool:
	if not vehicle.is_inside_tree() or vehicle.is_queued_for_deletion() \
			or not is_instance_valid(camera) or not camera.is_inside_tree() or not owns(vehicle):
		return false
	if _vehicle == vehicle:
		return true

	var previous := _vehicle
	if is_instance_valid(previous):
		_release_vehicle()
	else:
		var body := avatar.walking_body
		_walking_collision_layer = body.collision_layer
		_walking_collision_mask = body.collision_mask
		avatar.suspend_walking(self)
		body.collision_layer = 0
		body.collision_mask = 0
		body.velocity = Vector3.ZERO

	_vehicle = vehicle
	_vehicle_camera = camera
	vehicle.tree_exiting.connect(_on_vehicle_exiting)
	if vehicle is RoadVehicle3D or vehicle is Train3D:
		if not vehicle.plan_execution.running:
			vehicle.set_player_driving(true)
	_activate_camera(camera)
	UiState.set_gameplay_mouse_mode(Input.MOUSE_MODE_CONFINED)
	_notify_vehicle_changed(previous)
	return true


func can_take_controls() -> bool:
	return is_instance_valid(_vehicle) and not _vehicle.is_queued_for_deletion() \
		and not RouteTransferService.is_player_driving(_vehicle)


## Hand off motion before stopping the plan so a moving vehicle keeps its momentum.
func take_controls() -> bool:
	if not can_take_controls():
		return false
	var vehicle := _vehicle
	if vehicle is RoadVehicle3D or vehicle is Train3D:
		vehicle.set_player_driving(true)
		if vehicle.plan_execution.running:
			vehicle.plan_execution.stop(vehicle, "Stopped for manual driving")
		return true
	return false


## Start plan lets the current driver stay aboard as a passenger.
func release_controls_to_route(vehicle: Node) -> void:
	if vehicle == _vehicle and RouteTransferService.is_player_driving(vehicle):
		vehicle.set_player_driving(false)


func exit_vehicle() -> bool:
	if not is_instance_valid(_vehicle):
		return false
	var previous := _vehicle
	var exit_position := avatar.walking_position()
	if previous is RoadVehicle3D:
		exit_position = previous.global_position + previous.global_basis.x.normalized() * 3.0 + Vector3.UP * 0.5
	elif is_instance_valid(_vehicle_camera) and _vehicle_camera.is_inside_tree():
		exit_position = _vehicle_camera.global_position + Vector3(12, -1, 0)
	elif previous.is_inside_tree():
		exit_position = previous.global_position + Vector3(12, -1, 0)

	_release_vehicle()
	avatar.place_at(exit_position)
	_restore_walking()
	_activate_camera(avatar.walking_camera)
	UiState.set_gameplay_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_notify_vehicle_changed(previous)
	return true


## H while driving blows the vehicle's horn or whistle (VehicleHorn picks the sound).
## F switches the lights: the vehicle's while driving (VehicleLightsControl, the same for every kind
## of vehicle), the player's flashlight while walking.
func _unhandled_key_input(event: InputEvent) -> void:
	if UiState.is_world_input_blocked():
		return
	if not is_instance_valid(_vehicle):
		if event.is_action_pressed(&"lights") and is_instance_valid(avatar) and is_instance_valid(avatar.flashlight):
			avatar.flashlight.toggle()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"horn"):
		var horn := VehicleHorn.of(_vehicle)
		if horn != null:
			horn.blow()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"lights"):
		var lights := VehicleLightsControl.of(_vehicle)
		if lights != null:
			lights.toggle()
			get_viewport().set_input_as_handled()


func _on_vehicle_exiting() -> void:
	exit_vehicle()


func _release_vehicle() -> void:
	_vehicle.tree_exiting.disconnect(_on_vehicle_exiting)
	if RouteTransferService.is_player_driving(_vehicle):
		_vehicle.set_player_driving(false)
	_vehicle = null
	_vehicle_camera = null


func _restore_walking() -> void:
	var body := avatar.walking_body
	body.collision_layer = _walking_collision_layer
	body.collision_mask = _walking_collision_mask
	avatar.resume_walking(self)


func _activate_camera(camera: Camera3D) -> void:
	camera.make_current()
	if GlobalState.player == avatar:
		GlobalState.active_cam = camera
	camera_changed.emit(camera)


func _notify_vehicle_changed(previous: Node3D) -> void:
	vehicle_changed.emit(_vehicle)
	# Existing train controls still subscribe to these compatibility events.
	if previous is RoadVehicle3D:
		SignalBus.player_exited_road_vehicle.emit()
	elif previous is Train3D:
		SignalBus.player_exited_train.emit()
	if _vehicle is RoadVehicle3D:
		SignalBus.player_entered_road_vehicle.emit(_vehicle)
	elif _vehicle is Train3D:
		SignalBus.player_entered_train.emit(_vehicle)


func _exit_tree() -> void:
	if is_instance_valid(_vehicle):
		var previous := _vehicle
		_release_vehicle()
		_restore_walking()
		_notify_vehicle_changed(previous)
