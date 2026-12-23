## The two ends of a vehicle model, as named constants instead of a numbered enum.
##
## Each value is a StringName equal to its constant name, so a model scene stores `end = "REAR"`
## rather than a number. FRONT is the model's −Z end, the way the vehicle drives when nothing is
## reversed (Godot's forward, as for every vehicle model here); REAR is its +Z end.
## Used by VehicleLamp3D (which end a lamp shines out of) and RailVehicleCamera3D (which cab a camera
## looks out of).
class_name EnumVehicleEnd extends RefCounted

const FRONT := &"FRONT"
const REAR := &"REAR"

const ALL: Array[StringName] = [FRONT, REAR]

static func is_valid(value: Variant) -> bool:
	return (value is String or value is StringName) and StringName(value) in ALL

## The other end: what a vehicle shows at the back is the opposite of what it shows ahead.
static func opposite(end: StringName) -> StringName:
	return REAR if end == FRONT else FRONT
