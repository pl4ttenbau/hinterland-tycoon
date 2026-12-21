## VehicleLightsControl: the light switch of one vehicle, for every kind of vehicle.
##
## The player flips it with the `lights` action (F) while driving (see PlayerControl) or with the
## Lights button in the driving panel (BrakeReversePanel). Later the night switch of the day/night
## cycle flips it for vehicles nobody drives.
##
## Why a component node and not a property on a shared vehicle class: Train3D is a Node3D
## (through InventoryEntity3D) while RoadVehicle3D is Godot's VehicleBody3D, and GDScript allows
## only one base class, so the two cannot share a parent. Like VehicleHorn, this node hangs below
## the vehicle instead, and everything that switches lights only talks to it, never asking which
## kind of vehicle it is. Ships or anything else get lights the same way.
##
## This node only holds the state. The lamps themselves (VehicleLamp3D, plan step 2) sit in the
## vehicle model scenes at their real positions, because on a train they must move with each
## carriage, not with the Train3D node; this node will find and switch them on `lights_changed`.
class_name VehicleLightsControl extends Node3D

## Emitted when the lights actually change, not on a switch to the state they already have.
signal lights_changed(on: bool)

## The node name below the vehicle, the same in train_3d.tscn and on road vehicles.
const NODE_NAME: StringName = &"Lights"

var lights_on: bool = false:
	set(value):
		if lights_on == value:
			return
		lights_on = value
		lights_changed.emit(value)


## Switches the lights to the given state.
func switch(on: bool) -> void:
	lights_on = on


## Flips the lights and returns the new state.
func toggle() -> bool:
	lights_on = not lights_on
	return lights_on


## The light switch of a vehicle, or null when it is no vehicle.
## Trains carry theirs in train_3d.tscn; road vehicles get one on first use, the same way
## VehicleHorn.of() adds a horn, so the road vehicle scenes need no change.
static func of(vehicle: Node3D) -> VehicleLightsControl:
	if not is_instance_valid(vehicle):
		return null
	if vehicle is Train3D:
		return vehicle.get_node_or_null(NodePath(NODE_NAME)) as VehicleLightsControl
	if vehicle is RoadVehicle3D:
		var control := vehicle.get_node_or_null(NodePath(NODE_NAME)) as VehicleLightsControl
		if control == null:
			control = VehicleLightsControl.new()
			control.name = NODE_NAME
			vehicle.add_child(control)
		return control
	return null
