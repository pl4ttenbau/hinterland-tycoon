## Plays a road vehicle's drive animation (DriveAnimationData) at its real speed, so that hooves and wheels don't slide
## over the road: faster when it drives faster, backwards in reverse, paused while it stands. RoadVehicleFactory adds one
## to every vehicle whose catalog entry has a "drive_animation".
class_name VehicleDriveAnimation extends Node

## Slower than this counts as standing, in metres per second: a parked body still trembles a little on its springs.
const STANDING_MPS: float = 0.05

var vehicle: RoadVehicle3D
var data: DriveAnimationData
var player: AnimationPlayer


## The node for `model`, not yet in the tree, or null (with an error) when the model has no such animation.
static func create(_vehicle: RoadVehicle3D, model: Node3D, _data: DriveAnimationData) -> VehicleDriveAnimation:
	# Not "owned": the player belongs to the imported glTF scene inside the model.
	for candidate: AnimationPlayer in model.find_children("*", "AnimationPlayer", true, false):
		if not candidate.has_animation(_data.name):
			continue
		# glTF can't say that an animation repeats.
		candidate.get_animation(_data.name).loop_mode = Animation.LOOP_LINEAR
		var result := VehicleDriveAnimation.new()
		result.name = "DriveAnimation"
		result.vehicle = _vehicle
		result.data = _data
		result.player = candidate
		return result
	push_error("%s has no animation \"%s\"" % [model.name, _data.name])
	return null


func _process(_delta: float) -> void:
	show_speed(vehicle.signed_speed_mps())


## Move the model as at this speed, in metres per second; negative in reverse.
func show_speed(speed_mps: float) -> void:
	if absf(speed_mps) < STANDING_MPS:
		if player.is_playing():
			player.pause()
		return
	# Loops per second times the length of a loop: 1.0 is the speed it was animated for.
	player.speed_scale = speed_mps / data.metres_per_loop * player.get_animation(data.name).length
	if not player.is_playing():
		player.play(data.name)
