## The animation a vehicle model plays while it moves: the walk of a draught animal, or wheels and rods. From
## "drive_animation" in the vehicle catalog; played by VehicleDriveAnimation.
class_name DriveAnimationData extends Resource

## The animation's name as Godot shows it in the model's AnimationPlayer. Not its index: that can change with every
## export, and the wrong animation would play without anyone noticing.
@export var name: StringName
## How far the vehicle gets while the animation plays once. For wheels that turn once, their circumference; for hooves,
## how far a hoof moves back while on the ground, divided by the share of the loop it is there.
@export var metres_per_loop: float = 1.0


## Why `data` is no valid "drive_animation" entry, or "".
static func validation_error(data: Variant) -> String:
	if not data is Dictionary or not data.get("name") is String or data["name"].is_empty():
		return "drive_animation needs the name of the model's animation"
	var metres: Variant = data.get("metres_per_loop")
	if not (metres is float or metres is int) or not is_finite(float(metres)) or metres <= 0:
		return "drive_animation needs positive metres_per_loop"
	return ""


## From an entry that passed validation_error().
static func of_dict(data: Dictionary) -> DriveAnimationData:
	var result := DriveAnimationData.new()
	result.name = StringName(data["name"])
	result.metres_per_loop = float(data["metres_per_loop"])
	return result
