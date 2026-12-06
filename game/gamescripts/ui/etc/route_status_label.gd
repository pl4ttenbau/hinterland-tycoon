## One HUD line about the route plan of the bus or tram the player sits in: what the plan does
## ("Driving to point 2 of 3", "Waiting for a switch…") or why it stopped ("Point 2, action 1: …").
## Before this, a plan's status was only visible in the route dialog.
##
## While the player sits in the vehicle, automatic driving pauses (manual takeover keeps the plan's
## progress), so a running plan says so and how to resume. Hidden when walking, in a railway train,
## or for a vehicle whose plan was never started.
class_name RouteStatusLabel extends Label

## Seconds between refreshes: the status changes at most a few times per section.
const REFRESH_SECONDS: float = 0.25

var _since_refresh: float = REFRESH_SECONDS


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_since_refresh += delta
	if _since_refresh < REFRESH_SECONDS:
		return
	_since_refresh = 0.0
	var line: String = status_line(_route_vehicle())
	visible = not line.is_empty()
	text = line


## The line for `vehicle` (a RoadVehicle3D or tram Train3D, or null), "" when there is nothing to say.
static func status_line(vehicle: Node) -> String:
	if not is_instance_valid(vehicle):
		return ""
	var executor: AbstractRoutePlanExecutor = vehicle.get("plan_execution")
	if executor == null or (not executor.running and executor.status == "Not started"):
		return ""
	if executor.running:
		return "Route: %s · paused while you drive, leave the vehicle to resume" % executor.status
	return "Route: %s" % executor.status


func _route_vehicle() -> Node:
	var player := GlobalState.player
	if not is_instance_valid(player) or player.control == null:
		return null
	return player.control.current_route_vehicle()
