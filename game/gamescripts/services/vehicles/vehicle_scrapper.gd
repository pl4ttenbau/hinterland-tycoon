## Scraps a vehicle during play: a bus, truck, tram or train the player no longer wants, typically
## one that ended up in a river. No refund; cargo and passengers on board are lost with it.
##
## A vehicle hangs in several places, and scrapping undoes them in this order:
## 1. the player, if sitting in it, is put out next to it first (PlayerControl.exit_vehicle()), so
##    camera and controls are back on the avatar before the vehicle goes;
## 2. its route stops (the executor also takes it out of the passenger network);
## 3. it leaves its line (LineAssignment.release());
## 4. SignalBus.vehicle_scrapped tells listeners, with the line it ran on;
## 5. it leaves the vehicle lists right away and is freed at the end of the frame. (The lists would
##    drop it on tree exit anyway; doing it now keeps it out of anything drawn this frame.)
##
## Like StopEraser, a static service: the vehicle nodes and the stores stay free of each other.
class_name VehicleScrapper extends RefCounted


## Why `vehicle` can't be scrapped now, or "" when it can.
static func scrap_error(vehicle: Node) -> String:
	if not is_instance_valid(vehicle) or vehicle.is_queued_for_deletion():
		return "The vehicle is no longer available."
	if not (vehicle is RoadVehicle3D or vehicle is Train3D):
		return "Only buses, trucks, trams and trains can be scrapped."
	if vehicle.owned_by != null and not vehicle.owned_by.is_player():
		return "This vehicle belongs to %s." % vehicle.owned_by.owner_name
	return ""


## Scrap `vehicle`. Returns "" on success, else why not (nothing changes then).
static func scrap(vehicle: Node) -> String:
	var error: String = scrap_error(vehicle)
	if not error.is_empty():
		return error
	var player := GlobalState.player
	if is_instance_valid(player) and player.control.is_in_vehicle() \
			and (player.control.current_road_vehicle() == vehicle or player.control.current_train() == vehicle):
		player.control.exit_vehicle()
	var execution: AbstractRoutePlanExecutor = vehicle.get("plan_execution")
	if execution != null:
		execution.stop(vehicle, "Scrapped")
	var line_num: int = vehicle.line_num
	LineAssignment.release(vehicle)
	SignalBus.vehicle_scrapped.emit(vehicle, line_num)
	_unlist(vehicle)
	vehicle.queue_free()
	return ""


## Take `vehicle` out of the placer's and the game state's lists now.
static func _unlist(vehicle: Node) -> void:
	if vehicle is RoadVehicle3D and is_instance_valid(Managers.vehicles):
		Managers.vehicles.road_vehicles.erase(vehicle)
	elif vehicle is Train3D:
		if is_instance_valid(Managers.vehicles):
			Managers.vehicles.unregister_train(vehicle)
		else:
			GlobalState.trains.erase(vehicle)
