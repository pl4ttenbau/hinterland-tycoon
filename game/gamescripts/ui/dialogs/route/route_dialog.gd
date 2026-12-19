## Edits a bus's or a tram's route plan: which places it visits, in order (RoutePointsEditor), and
## how it serves each stop, in a StopServiceDialog opened on top: when a stop is added, on "Edit
## stop" and on a double-click. Until 2026-11-28 load/unload actions were added one by one on a tab.
## Trams (a Train3D led by a TramVehicle3D) visit stops only, and only stops on tram
## track are offered; buses also visit road markers and depots. Railway trains (any other Train3D,
## train routing step 5) visit rail stops and rail markers on track of their gauge. Validation and
## driving belong to the vehicle's executor (RoadPlanExecutor / TramPlanExecutor / TrainPlanExecutor).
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
##
## "Runs on" at the top picks between the vehicle's own route and the transit lines of its kind
## (lines plan step 3b). With a line picked, the list shows the line's route read-only, and Save and
## Start both put the vehicle on the line (LineAssignment.assign(), which starts it). Picking "Own
## route" again and saving takes a vehicle off its line. Lines are made in the Lines dialog ("New
## line…"); until 2026-12-01 "New line from route" made one here. Own routes are to go away once
## lines cover everything.
##
## Opened with for_line() instead, it edits a line's route (Line Manager step 1, from the Lines
## dialog): no vehicle, no "Runs on" and no Start. Save hands the route to LineRouteUpdate, which
## checks it against the line's vehicles and gives it to them at once.
class_name RouteDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/route/route_dialog.tscn"

## The bus (RoadVehicle3D), tram or train (Train3D): all have route_plan and plan_execution. Null
## when editing a line.
var vehicle: Node
## The line whose route is edited (for_line()), or null when editing a vehicle's route.
var line: TransitLine
## The draft being edited, shared with the points editor, which mutates it in place. While a line
## is picked, a copy of the line's plan that is only shown.
var plan: RoutePlan
## The own-route draft, kept while a line is picked so switching back finds the player's edits.
var _own_plan: RoutePlan
## Line number per "Runs on" item; 0 is the own route (first item).
var _line_nums: Array[int] = []

@onready var _points_editor: RoutePointsEditor = %"Route points"


static func create(source_vehicle: Node) -> RouteDialog:
	var scene := load(SCENE_PATH) as PackedScene
	var dialog := scene.instantiate() as RouteDialog
	dialog.vehicle = source_vehicle
	return dialog


## A dialog editing `target`'s route rather than a vehicle's.
static func for_line(target: TransitLine) -> RouteDialog:
	var scene := load(SCENE_PATH) as PackedScene
	var dialog := scene.instantiate() as RouteDialog
	dialog.line = target
	return dialog


func _ready() -> void:
	# 1. Wiring.
	_connect_signals()
	if line != null:
		_ready_for_line()
		return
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
	_own_plan = plan
	%RepeatRoute.set_pressed_no_signal(plan.repeat_route)
	var markers: RoadMarkerStore = Managers.roads.markers if is_instance_valid(Managers.roads) else null
	var stops: Dictionary = _all_stops()
	var depots: Array[RoadDepotData] = GlobalState.road_depots
	title_text = _title()
	if _is_tram():
		markers = null
		depots = []
		_points_editor.set_stops_only()
		stops = _tram_stops(stops)
	elif _is_train():
		markers = null
		depots = []
		_points_editor.set_rail_points(_train_markers())
		stops = _train_stops(stops)
	# Open with the execution state ("Not started", "Stopped", …) as a reminder
	# that a saved plan only drives once it is started.
	show_status("%s. Start the plan to drive automatically. You can stay aboard." % vehicle.plan_execution.status)
	_points_editor.edit(plan, markers, stops, depots, _capacity())
	_fill_lines()
	var current: TransitLine = LineAssignment.line_of(vehicle)
	if current != null:
		_pick_line(current.num)


func _connect_signals() -> void:
	# Points editor messages are guidance (e.g. "No markers yet").
	_points_editor.status_changed.connect(show_status)
	_points_editor.service_requested.connect(_edit_service)
	%OkButton.pressed.connect(_save)
	%StartButton.pressed.connect(_start)
	%RepeatRoute.toggled.connect(_on_repeat_route_toggled)
	%Line.item_selected.connect(_on_line_selected)


## Editing a line's route: the same points editor on a draft of the line's plan, without the
## vehicle-only parts.
func _ready_for_line() -> void:
	%LineRow.visible = false
	%StartButton.visible = false
	title_text = _title()
	if Managers.lines == null or Managers.lines.get_by_num(line.num) != line:
		show_status("This line is no longer available.", StatusTone.ERROR)
		%OkButton.disabled = true
		%RepeatRoute.disabled = true
		return
	plan = line.plan.duplicate(true)
	_own_plan = plan
	%RepeatRoute.set_pressed_no_signal(plan.repeat_route)
	var markers: RoadMarkerStore = Managers.roads.markers if is_instance_valid(Managers.roads) else null
	var stops: Dictionary = _all_stops()
	var depots: Array[RoadDepotData] = GlobalState.road_depots
	if _is_tram():
		markers = null
		depots = []
		_points_editor.set_stops_only()
		stops = _tram_stops(stops)
	elif _is_train():
		markers = null
		depots = []
		_points_editor.set_rail_points(_train_markers())
		stops = _train_stops(stops)
	var count: int = LineAssignment.vehicles_of(line).size()
	show_status("No vehicles run on %s yet." % line.display_name() if count == 0
		else "Save hands the new route to the %s on %s." % ["vehicle" if count == 1 else "%d vehicles" % count, line.display_name()])
	_points_editor.edit(plan, markers, stops, depots, _capacity())


#region Lines
## Offer "Own route" and the lines this vehicle fits. The row is hidden for vehicles that can't run
## on lines and in a session without a line store; the picker is disabled while there is no line of
## the vehicle's kind yet, with a hint where lines are made.
func _fill_lines() -> void:
	var picker: OptionButton = %Line
	picker.clear()
	_line_nums.clear()
	picker.add_item("Own route")
	_line_nums.append(0)
	var mode: StringName = LineAssignment.mode_of(vehicle)
	%LineRow.visible = Managers.lines != null and not mode.is_empty()
	if not %LineRow.visible:
		return
	for line: TransitLine in Managers.lines.of_mode(mode):
		picker.add_item(line.display_name())
		_line_nums.append(line.num)
	picker.disabled = _line_nums.size() == 1
	picker.tooltip_text = "No lines for this vehicle yet: make one in the Lines dialog (L)." if picker.disabled \
		else "Its own route, or a line it shares with other vehicles."
	picker.select(0)


## The picked line, or null for the own route.
func picked_line() -> TransitLine:
	var index: int = (%Line as OptionButton).selected
	if index <= 0 or index >= _line_nums.size() or Managers.lines == null:
		return null
	return Managers.lines.get_by_num(_line_nums[index])


## Pick line `num` in "Runs on" as if the player had (0: the own route).
func _pick_line(num: int) -> void:
	var index: int = maxi(_line_nums.find(num), 0)
	(%Line as OptionButton).select(index)
	_on_line_selected(index)


## Show the picked line's route read-only, or the own-route draft editable again.
func _on_line_selected(_index: int) -> void:
	var line: TransitLine = picked_line()
	plan = line.plan.duplicate(true) if line != null else _own_plan
	_points_editor.set_read_only(line != null)
	_points_editor.show_plan(plan)
	%RepeatRoute.set_pressed_no_signal(plan.repeat_route)
	%RepeatRoute.disabled = line != null
	if line != null:
		show_status("Runs on %s. Save assigns the line. Start runs it automatically." % line.display_name())
	else:
		clear_status()


## Save or Start with a line picked: put the vehicle on it, which also starts it.
func _join_picked_line(line: TransitLine, drive_automatically: bool = false) -> void:
	var error: String = LineAssignment.assign(vehicle, line)
	if error.is_empty():
		if drive_automatically:
			_release_player_controls()
		close_all()
	else:
		show_status(error, StatusTone.ERROR)
#endregion


## The checkbox edits only the draft; Save/Start publish it, Cancel discards it. AUTO stops look
## round the loop when the route repeats, so their summaries change with it.
func _on_repeat_route_toggled(enabled: bool) -> void:
	plan.repeat_route = enabled
	_points_editor.refresh_points(_points_editor.selected_index())


## What the vehicle carries (AUTO and the panels depend on it); null if unknown. For a line, what its
## first vehicle carries, or null (everything) while it has none.
func _capacity() -> GoodsCapacity:
	if line != null:
		var vehicles: Array[Node] = LineAssignment.vehicles_of(line)
		return RouteTransferService.capacity_of(vehicles[0]) if not vehicles.is_empty() else null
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
	if line != null:
		return "Line route · %s" % line.display_name()
	var type: VehicleTypeData = null
	if vehicle is RoadVehicle3D and vehicle.vehicle_obj != null:
		type = vehicle.vehicle_obj.veh_type
	elif vehicle is Train3D and is_instance_valid(vehicle.locomotive) and vehicle.locomotive.vehicle_obj != null:
		type = vehicle.locomotive.vehicle_obj.veh_type
	var kind: String = "Tram route" if _is_tram() else "Train route" if _is_train() else "Route"
	return kind if type == null or type.display_name.is_empty() else "%s · %s" % [kind, type.display_name]


func _is_tram() -> bool:
	if line != null:
		return line.mode == EnumInfrDomain.TRAM
	return vehicle is Train3D and vehicle.locomotive is TramVehicle3D


## A railway train, or a line for them.
func _is_train() -> bool:
	if line != null:
		return line.mode == EnumInfrDomain.RAIL
	return vehicle is Train3D and not vehicle.locomotive is TramVehicle3D


## The gauge (rail infrastructure type key) the train runs on, "" when not known (a line: its trains
## are checked when they join, and every gauge is offered).
func _train_gauge() -> String:
	if line != null or not vehicle is Train3D or not is_instance_valid(vehicle.locomotive):
		return ""
	var data: VehicleData = vehicle.locomotive.vehicle_obj
	if data == null or data.veh_type == null or data.veh_type.usable_infr == null:
		return ""
	return data.veh_type.usable_infr.subtype


## Whether a train of the dialog's gauge can run on `track_num`: it exists, and its gauge fits.
func _fits_gauge(track_num: int) -> bool:
	var rails: RailsLoader = Managers.rails if is_instance_valid(Managers.rails) else null
	var track: RailTrackData = rails.track_storage.find(track_num) as RailTrackData if rails != null else null
	var gauge: String = _train_gauge()
	return track != null and (gauge.is_empty() or InfrType.rail_gauges_compatible(track.infr_type_key, gauge))


## The stops a train can stand at: rail stops on track of its gauge. The actions editor still gets all
## stops, because passenger destinations may lie anywhere.
func _train_stops(stops: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for id: int in stops:
		var stop := stops[id] as RailStationData
		if stop != null and _fits_gauge(stop.track_num):
			result[id] = stop
	return result


## The rail markers a train can visit: those on track of its gauge, in a store of their own for the
## points editor (the markers themselves are shared, not copied).
func _train_markers() -> RailMarkerStore:
	var result := RailMarkerStore.new()
	if not is_instance_valid(Managers.rails):
		return result
	for marker: RailMarkerData in Managers.rails.markers.markers:
		if _fits_gauge(marker.track_num):
			result.markers.append(marker)
	return result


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
	if line != null:
		var line_error: String = LineRouteUpdate.apply(line, plan)
		show_status(line_error, StatusTone.ERROR)
		if line_error.is_empty():
			close_all()
		return
	if not is_instance_valid(vehicle):
		show_status("This vehicle is no longer available.", StatusTone.ERROR)
		return
	# Validate against the network as it is now, not as it was when the dialog
	# opened, with the same check the executor makes on start (for a bus only
	# the roads its type may use, for a tram the tram network).
	if picked_line() != null:
		_join_picked_line(picked_line())
		return
	var error: String = vehicle.plan_execution.validate(vehicle, plan)
	# An empty error also clears an earlier message.
	show_status(error, StatusTone.ERROR)
	if error.is_empty():
		# A running plan drives a frozen copy of the old plan; stop it so the
		# vehicle never keeps driving something the player just replaced.
		vehicle.plan_execution.stop(vehicle)
		vehicle.route_plan = plan
		# Its own route now, so it no longer runs on a line.
		LineAssignment.release(vehicle)
		close_all()


## Publishes the draft and starts driving it.
func _start() -> void:
	if not is_instance_valid(vehicle):
		show_status("This vehicle is no longer available.", StatusTone.ERROR)
		return
	# The executor starts whatever vehicle.route_plan holds, so swap the draft in,
	# and swap the old plan back if it refuses (invalid plan, no road network…).
	if picked_line() != null:
		_join_picked_line(picked_line(), true)
		return
	var previous: RoutePlan = vehicle.route_plan
	vehicle.route_plan = plan
	if vehicle.plan_execution.start(vehicle):
		LineAssignment.release(vehicle)
		_release_player_controls()
		close_all()
	else:
		vehicle.route_plan = previous
		# The executor explains why in its status.
		show_status(vehicle.plan_execution.status, StatusTone.ERROR)


func _release_player_controls() -> void:
	var player := GlobalState.player
	if is_instance_valid(player):
		player.control.release_controls_to_route(vehicle)
