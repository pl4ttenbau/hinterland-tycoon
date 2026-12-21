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
## The lamps themselves sit in the vehicle model scenes (VehicleLamps with VehicleLamp3D inside),
## because on a train they must move with each carriage, not with the Train3D node. This node works
## out what each end of each vehicle shows and tells the VehicleLamps of that vehicle (refresh()),
## whenever something changes that matters:
## - the lights are switched,
## - the train reverses (TrainMovement.reversing): the other end now leads,
## - the consist changes (Train3D.consist_changed): spawning, coupling, splitting.
##
## On a train only its two outer ends light up, like on a real one: white at the leading end, red at
## the trailing end (see end_state()). The ends where two vehicles are coupled stay dark, so a
## locomotive in the middle of a train or a wagon behind the engine shows nothing there.
class_name VehicleLightsControl extends Node

## Emitted when the lights actually change, not on a switch to the state they already have.
signal lights_changed(on: bool)

## The node name below the vehicle, the same in train_3d.tscn and on road vehicles.
const NODE_NAME: StringName = &"Lights"

var lights_on: bool = false:
	set(value):
		if lights_on == value:
			return
		lights_on = value
		refresh()
		lights_changed.emit(value)


func _ready() -> void:
	## Wired here, not in the scene: the train scene and the road vehicles that get this node on
	## demand both end up here. Both signals come from the train itself and die with it.
	var train := get_parent() as Train3D
	if train != null:
		train.consist_changed.connect(refresh)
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


## Tells the lamps of the vehicle what to show now. Cheap enough to call on every change: it only asks
## each vehicle's VehicleLamps, which happens on a switch, a reverse or a coupling, never per frame.
func refresh() -> void:
	var vehicle := get_parent()
	if vehicle is Train3D:
		var train := vehicle as Train3D
		var count: int = train.vehicles.size()
		var reversed: bool = train.movement != null and train.movement.is_reversed
		for index: int in range(count):
			var carriage: RailVehicle3D = train.vehicles[index]
			var lamps := VehicleLamps.of(carriage)
			if lamps != null:
				lamps.show_ends(
					_lit(end_state(index, count, reversed, carriage.faces_rear, EnumVehicleEnd.FRONT)),
					_lit(end_state(index, count, reversed, carriage.faces_rear, EnumVehicleEnd.REAR)))
		return
	## A road vehicle (or anything else) is one body that always drives towards its FRONT end.
	var lamps := VehicleLamps.of(vehicle)
	if lamps != null:
		lamps.show_ends(_lit(VehicleLamps.EndState.LEADING), _lit(VehicleLamps.EndState.TRAILING))


## What an end shows with the switch as it is: nothing while the lights are off.
func _lit(state: VehicleLamps.EndState) -> VehicleLamps.EndState:
	return state if lights_on else VehicleLamps.EndState.DARK


## What the given end of vehicle `index` (of `count`) shows within its train, with the lights on.
##
## Two facts from TrainMovement decide it:
## - Which vehicle leads: the first one (index 0), or the last one once the train is reversed.
## - Which end of a vehicle points the way the train drives. The rail curve's −Z points along the
##   direction of travel, and place_vehicles() turns a vehicle round when is_reversed != faces_rear;
##   so a vehicle's FRONT (−Z) end points forward exactly when is_reversed == faces_rear.
## The end pointing forward on the leading vehicle leads; the end pointing back on the last one trails;
## every other end is coupled to a neighbour and stays dark. A single vehicle leads and trails at once.
static func end_state(index: int, count: int, is_reversed: bool, faces_rear: bool,
		end: StringName) -> VehicleLamps.EndState:
	var points_forward: bool = (end == EnumVehicleEnd.FRONT) == (is_reversed == faces_rear)
	var leading_index: int = count - 1 if is_reversed else 0
	var trailing_index: int = 0 if is_reversed else count - 1
	if points_forward and index == leading_index:
		return VehicleLamps.EndState.LEADING
	if not points_forward and index == trailing_index:
		return VehicleLamps.EndState.TRAILING
	return VehicleLamps.EndState.DARK


## The light switch of a vehicle, or null when it is no vehicle.
## Trains carry theirs in train_3d.tscn; road vehicles get one on first use, the same way
## VehicleHorn.of() adds a horn, so the road vehicle scenes need no change.
static func of(vehicle: Node3D) -> VehicleLightsControl:
	if not is_instance_valid(vehicle) or not (vehicle is Train3D or vehicle is RoadVehicle3D):
		return null
	var control := vehicle.get_node_or_null(NodePath(NODE_NAME)) as VehicleLightsControl
	if control == null and vehicle is RoadVehicle3D:
		control = VehicleLightsControl.new()
		control.name = NODE_NAME
		vehicle.add_child(control)
	return control
