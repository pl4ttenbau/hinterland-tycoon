## Edits a bus's or a tram's route plan: which places it visits, in order (RoutePointsEditor), and
## how it serves each stop, in a StopServiceDialog opened on top: when a stop is added, on "Edit
## stop" and on a double-click. Until 2026-11-28 load/unload actions were added one by one on a tab.
## Trams (a Train3D led by a TramVehicle3D) visit stops only, and only stops on tram
## track are offered; buses also visit road markers and depots. Validation and
## driving belong to the vehicle's executor (RoadPlanExecutor / TramPlanExecutor).
## Was RoadRouteDialog until 2026-11-27, when trams got routes too.
##
## The dialog works on a draft, a deep copy of the vehicle's plan. The points editor changes that
## draft directly, the stop service dialog hands back an edited point for it; the vehicle's own plan stays untouched until the
## player presses Save or Start. Cancel or Escape simply drops the draft.
## - Save: validates the draft and makes it the vehicle's plan. A plan that was
##   running is stopped, because the executor drives a frozen copy of the old plan.
## - Start: makes the draft the vehicle's plan and starts driving it. The executor
##   validates it and freezes its own copy, so later edits never change a segment
##   that is already being driven.
class_name RouteDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/route/route_dialog.tscn"

## The bus (RoadVehicle3D) or tram (Train3D): both have route_plan and plan_execution.
var vehicle: Node
## The draft being edited, shared with the points editor, which mutates it in place.
var plan: RoutePlan

@onready var _points_editor: RoutePointsEditor = %"Route points"


static func create(source_vehicle: Node) -> RouteDialog:
	var scene := load(SCENE_PATH) as PackedScene
	var dialog := scene.instantiate() as RouteDialog
	dialog.vehicle = source_vehicle
	return dialog


func _ready() -> void:
	# 1. Wiring.
	_connect_signals()
	# 2. Guard: the vehicle may be gone by the time the dialog opens. Keep the
	#    dialog open with the reason; only Cancel remains usable.
	if not is_instance_valid(vehicle):
		show_status("This vehicle is no longer available.", StatusTone.ERROR)
		%OkButton.disabled = true
		%StartButton.disabled = true
		%RepeatRoute.disabled = true
		return
	# 3. Content: copy the plan into the draft and hand it to the points editor.
	#    Markers may be missing on maps without a road network; the points editor
	#    then just offers no marker targets.
	plan = vehicle.route_plan.duplicate(true)
	%RepeatRoute.set_pressed_no_signal(plan.repeat_route)
	var markers: RoadMarkerStore = Managers.roads.markers if is_instance_valid(Managers.roads) else null
	var stops: Dictionary = _all_stops()
	var depots: Array[RoadDepotData] = GlobalState.road_depots
	title_text = _title()
	if _is_tram():
		markers = null
		depots = []
		_points_editor.set_stops_only()
	# Open with the execution state ("Not started", "Stopped", …) as a reminder
	# that a saved plan only drives once it is started.
	show_status("%s. Start the plan, then leave the vehicle for automatic driving." % vehicle.plan_execution.status)
	_points_editor.edit(plan, markers, _tram_stops(stops) if _is_tram() else stops, depots, _capacity())


func _connect_signals() -> void:
	# Points editor messages are guidance (e.g. "No markers yet").
	_points_editor.status_changed.connect(show_status)
	_points_editor.service_requested.connect(_edit_service)
	%OkButton.pressed.connect(_save)
	%StartButton.pressed.connect(_start)
	%RepeatRoute.toggled.connect(_on_repeat_route_toggled)


## The checkbox edits only the draft; Save/Start publish it, Cancel discards it. AUTO stops look
## round the loop when the route repeats, so their summaries change with it.
func _on_repeat_route_toggled(enabled: bool) -> void:
	plan.repeat_route = enabled
	_points_editor.refresh_points(_points_editor.selected_index())


## What the vehicle carries (AUTO and the panels depend on it); null if unknown.
func _capacity() -> GoodsCapacity:
	return RouteTransferService.capacity_of(vehicle) if is_instance_valid(vehicle) else null


## Open the stop service dialog on top for point `index`. `added`: the stop was just added, so
## Cancel takes it out again rather than leaving a stop the player never confirmed.
func _edit_service(index: int, added: bool) -> void:
	var service := StopServiceDialog.create(plan, index, _all_stops(), _capacity())
	service.closed.connect(_on_service_closed.bind(index, added))
	get_tree().root.add_child(service)


## The stop service dialog's answer: the edited point on Save, null on Cancel.
func _on_service_closed(result: Variant, index: int, added: bool) -> void:
	if result is RoutePoint:
		_points_editor.set_point(index, result)
	elif added:
		_points_editor.discard_point(index)


## Every stop by number, rail and road alike. The editors pick out the road stops.
func _all_stops() -> Dictionary:
	return Managers.interchanges.stops_by_num if is_instance_valid(Managers.interchanges) else {}


## "Tram route · Königsberg tram", "Route · IFA W50": which vehicle's plan this is. Trucks are road
## vehicles too, so a bus-only "Bus route" would be wrong.
func _title() -> String:
	var type: VehicleTypeData = null
	if vehicle is RoadVehicle3D and vehicle.vehicle_obj != null:
		type = vehicle.vehicle_obj.veh_type
	elif vehicle is Train3D and is_instance_valid(vehicle.locomotive) and vehicle.locomotive.vehicle_obj != null:
		type = vehicle.locomotive.vehicle_obj.veh_type
	var kind: String = "Tram route" if _is_tram() else "Route"
	return kind if type == null or type.display_name.is_empty() else "%s · %s" % [kind, type.display_name]


func _is_tram() -> bool:
	return vehicle is Train3D


## The stops a tram can stand at: road stops with a place on a running track (see
## TramTrackNetwork.stop_points()). The actions editor still gets all stops, because passenger
## destinations may lie anywhere.
func _tram_stops(stops: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var network: TramTrackNetwork = Managers.tram_tracks.network if is_instance_valid(Managers.tram_tracks) else null
	if network == null:
		return result
	for id: int in stops:
		var stop := stops[id] as RoadStationData
		if stop != null and not network.stop_points(stop).is_empty():
			result[id] = stop
	return result


## Publishes the draft as the vehicle's plan without starting it.
func _save() -> void:
	if not is_instance_valid(vehicle):
		show_status("This vehicle is no longer available.", StatusTone.ERROR)
		return
	# Validate against the network as it is now, not as it was when the dialog
	# opened, with the same check the executor makes on start (for a bus only
	# the roads its type may use, for a tram the tram network).
	var error: String = vehicle.plan_execution.validate(vehicle, plan)
	# An empty error also clears an earlier message.
	show_status(error, StatusTone.ERROR)
	if error.is_empty():
		# A running plan drives a frozen copy of the old plan; stop it so the
		# vehicle never keeps driving something the player just replaced.
		vehicle.plan_execution.stop(vehicle)
		vehicle.route_plan = plan
		close_all()


## Publishes the draft and starts driving it.
func _start() -> void:
	if not is_instance_valid(vehicle):
		show_status("This vehicle is no longer available.", StatusTone.ERROR)
		return
	# The executor starts whatever vehicle.route_plan holds, so swap the draft in,
	# and swap the old plan back if it refuses (invalid plan, no road network…).
	var previous: RoutePlan = vehicle.route_plan
	vehicle.route_plan = plan
	if vehicle.plan_execution.start(vehicle):
		close_all()
	else:
		vehicle.route_plan = previous
		# The executor explains why in its status.
		show_status(vehicle.plan_execution.status, StatusTone.ERROR)
