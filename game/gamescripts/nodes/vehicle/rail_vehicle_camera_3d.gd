## RailVehicleCamera3D: a cab camera in a rail vehicle model, knowing which end of the vehicle it
## looks out of.
##
## Why: a train cannot turn round. Driving it backwards, the player should look out of the cab at the
## other end, as a real driver changes cabs (see the train reverse camera idea). So a motored vehicle
## gets one camera per cab, each marked with its `end`; the driving view can then pick the camera of
## whichever end leads (FRONT when the vehicle's −Z end leads, see VehicleLightsControl.end_state()).
## For now the driving view still takes the first node named "Camera3D" (Train3D.get_cam()); turning
## a model's camera into this class changes nothing until that switch is built.
##
## Placing one: give the model's Camera3D this script (or add a new one), put it where the driver's
## eyes are in that cab, and set `end`. The REAR camera is turned round to look along +Z.
class_name RailVehicleCamera3D extends Camera3D

## The end of the vehicle this camera looks out of: FRONT (−Z) or REAR (+Z), see EnumVehicleEnd.
## Stored as text in the scene, so it cannot shift when ends are added (there will not be any).
@export_enum("FRONT", "REAR") var end: String = "FRONT"


## The camera of a vehicle model that looks out of the given end, or null when it has none.
static func find_in(vehicle: Node, looking_out_of: StringName) -> RailVehicleCamera3D:
	if not is_instance_valid(vehicle):
		return null
	for node: Node in vehicle.find_children("*", "RailVehicleCamera3D", true, false):
		var camera := node as RailVehicleCamera3D
		if StringName(camera.end) == looking_out_of:
			return camera
	return null
