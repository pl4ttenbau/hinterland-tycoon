## One HUD line about the route plan of the vehicle the player sits in: what the plan does
## ("Driving to point 2 of 3", "Waiting for a switch…") or why it stopped ("Point 2, action 1: …").
## Before this, a plan's status was only visible in the route dialog.
##
## A passenger can take the controls from the action wheel. A line set by a manual driver
## waits for them to leave the driver's seat.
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


## The line for `vehicle` (a RoadVehicle3D or Train3D, or null), "" when there is nothing to say.
static func status_line(vehicle: Node) -> String:
	if not is_instance_valid(vehicle):
		return ""
	var executor: AbstractRoutePlanExecutor = vehicle.get("plan_execution")
	if executor == null or (not executor.running and executor.status == "Not started"):
		return ""
	if executor.running and RouteTransferService.is_player_driving(vehicle):
		return "Route: %s · paused while you drive, leave the vehicle to resume" % executor.status
	if not RouteTransferService.is_player_driving(vehicle):
		return "Route: %s · Take controls in the action wheel" % executor.status
	return "Route: %s" % executor.status


func _route_vehicle() -> Node:
	var player := GlobalState.player
	if not is_instance_valid(player) or player.control == null:
		return null
	return player.control.current_route_vehicle()
