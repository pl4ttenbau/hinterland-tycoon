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
## The lamps themselves (VehicleLamp3D) sit in the vehicle model scenes at their real positions,
## because on a train they must move with each carriage, not with the Train3D node. This node finds
## them and tells each one what to show (refresh()), whenever something changes that matters:
## - the lights are switched (`lights_changed`),
## - the train reverses (TrainMovement.reversing): the other end now leads,
## - the consist changes (Train3D.consist_changed, on_vehicle_added): coupling, splitting, spawning.
##
## On a train only its two outer ends light up, like on a real one: white at the leading end, red at
## the trailing end (see end_role()). The ends where two vehicles are coupled stay dark, so a
## locomotive in the middle of a train or a wagon behind the engine shows nothing there.
class_name VehicleLightsControl extends Node3D

## What one end of one vehicle is within its train, for its lamps.
enum EndRole {
	## The train's front end, in the direction it drives: head lamps (white).
	LEADING,
	## The train's back end: tail lamps (red).
	TRAILING,
	## Coupled to another vehicle: dark.
	INNER,
}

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


func _ready() -> void:
	## Wired here, not in the scene: the train scene and the road vehicles that get this node on
	## demand both end up here. All of these come from the vehicle itself and die with it.
	lights_changed.connect(refresh.unbind(1))
	var train := get_parent() as Train3D
	if train != null:
		train.consist_changed.connect(refresh)
		train.on_vehicle_added.connect(refresh.unbind(1))
		if train.movement != null:
			train.movement.reversing.connect(refresh)
	refresh()


## Switches the lights to the given state.
func switch(on: bool) -> void:
	lights_on = on


## Flips the lights and returns the new state.
func toggle() -> bool:
	lights_on = not lights_on
	return lights_on


## Tells every lamp of the vehicle what to show now. Cheap enough to call on every change: it only
## walks the vehicle models, which happens on a switch, a reverse or a coupling, never per frame.
func refresh() -> void:
	var vehicle := get_parent() as Node3D
	if vehicle == null:
		return
	if vehicle is Train3D:
		_refresh_train(vehicle as Train3D)
		return
	## A road vehicle (or anything else) is one body that always drives towards its FRONT end.
	for lamp: VehicleLamp3D in lamps_of(vehicle):
		lamp.show_state(lights_on, lamp.end == VehicleLamp3D.End.FRONT)


func _refresh_train(train: Train3D) -> void:
	var count: int = train.vehicles.size()
	var reversed: bool = train.movement != null and train.movement.is_reversed
	for index: int in range(count):
		var vehicle: RailVehicle3D = train.vehicles[index]
		if not is_instance_valid(vehicle):
			continue
		for lamp: VehicleLamp3D in lamps_of(vehicle):
			var role := end_role(index, count, reversed, vehicle.faces_rear, lamp.end)
			lamp.show_state(lights_on and role != EndRole.INNER, role == EndRole.LEADING)


## What the given end of vehicle `index` (of `count`) is within its train.
##
## Two facts from TrainMovement decide it:
## - Which vehicle leads: the first one (index 0), or the last one once the train is reversed.
## - Which end of a vehicle points the way the train drives. The rail curve's −Z points along the
##   direction of travel, and place_vehicles() turns a vehicle round when is_reversed != faces_rear;
##   so a vehicle's FRONT (−Z) end points forward exactly when is_reversed == faces_rear.
## The end pointing forward on the leading vehicle leads; the end pointing back on the last one trails;
## every other end is coupled to a neighbour. A single vehicle leads and trails at once.
static func end_role(index: int, count: int, is_reversed: bool, faces_rear: bool,
		lamp_end: VehicleLamp3D.End) -> EndRole:
	var points_forward: bool = (lamp_end == VehicleLamp3D.End.FRONT) == (is_reversed == faces_rear)
	var leading_index: int = count - 1 if is_reversed else 0
	var trailing_index: int = 0 if is_reversed else count - 1
	if points_forward and index == leading_index:
		return EndRole.LEADING
	if not points_forward and index == trailing_index:
		return EndRole.TRAILING
	return EndRole.INNER


## All lamps in one vehicle model (a carriage, a road vehicle), at any depth.
static func lamps_of(vehicle: Node) -> Array[VehicleLamp3D]:
	var lamps: Array[VehicleLamp3D] = []
	for node: Node in vehicle.find_children("*", "VehicleLamp3D", true, false):
		lamps.append(node as VehicleLamp3D)
	return lamps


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
