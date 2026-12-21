## VehicleLamps: the node right below a vehicle model's root that holds all its VehicleLamp3D lamps.
##
## The lamp component of one vehicle model. Every model keeps its lamps together here, so the scene tree
## stays tidy and the lights find them without searching the whole model. It takes one instruction per
## end of the vehicle (show_ends(), an EndState each) and hands it to the lamps on that end; each lamp's
## `kind` then decides its colour. Who works out the instruction is VehicleLightsControl: it knows
## whether the lights are on and, on a train, which end leads.
##
## No separate register of lamps: the child list is the register. Godot keeps it right when lamps are
## added, removed or moved in the editor or in code, and also for a model outside the scene tree (a
## second list kept by _enter_tree() would miss those). Asking it is cheap, and only happens on a
## switch, a reverse or a coupling, never per frame.
##
## Placing lamps (see VehicleLamp3D): add one VehicleLamps right below the model root, named
## VehicleLamps, and the lamps inside it.
@tool
@icon("res://assets/icons/nodes_3d/icon_vehicle_lamps.svg")
class_name VehicleLamps extends Node3D

## What one end of a vehicle shows, as VehicleLightsControl works it out.
enum EndState {
	## Lights off, or the end is coupled to another vehicle.
	DARK,
	## The end leads, in the direction the vehicle drives: head lamps (white).
	LEADING,
	## The end trails: tail lamps (red).
	TRAILING,
}

## The name below the model root, where of() looks.
const NODE_NAME: StringName = &"VehicleLamps"


## The lamps node of a vehicle model, or null when the model has no lamps.
static func of(vehicle: Node) -> VehicleLamps:
	if not is_instance_valid(vehicle):
		return null
	return vehicle.get_node_or_null(NodePath(NODE_NAME)) as VehicleLamps


## All lamps of the model.
func lamps() -> Array[VehicleLamp3D]:
	var result: Array[VehicleLamp3D] = []
	for node: Node in get_children():
		if node is VehicleLamp3D:
			result.append(node as VehicleLamp3D)
	return result


## Tells every lamp what its end shows now.
func show_ends(front: EndState, rear: EndState) -> void:
	for lamp: VehicleLamp3D in lamps():
		lamp.show_state(front if lamp.end == EnumVehicleEnd.FRONT else rear)


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if name != NODE_NAME:
		warnings.append("Name this node \"%s\", or the lights do not find the lamps in it." % NODE_NAME)
	if lamps().is_empty():
		warnings.append("Add the model's lamps (VehicleLamp3D) here.")
	return warnings
