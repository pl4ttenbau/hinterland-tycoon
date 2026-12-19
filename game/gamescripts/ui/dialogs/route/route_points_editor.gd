## The route points of the route dialog (buses and trams): the ordered list of places the vehicle
## visits, each stop with a summary of what the vehicle does there ("Barth-Bakery · auto: ↑ grains").
## Edits the dialog's draft plan in place.
##
## How a stop is served is edited in the StopServiceDialog, which the route dialog opens: this editor
## only asks for it (service_requested) when a stop is added, on "Edit stop" and on a double-click,
## and takes the answer back through set_point() / discard_point(). New stops start on AUTO.
##
## A point targets a stop, a depot or a road marker by number. Older plans can
## also hold road/node points (Kind.NODE); they still show and validate here,
## but new ones cannot be added. Railway trains (set_rail_points(), train routing step 5) visit rail
## stops and rail markers instead.
class_name RoutePointsEditor extends VBoxContainer

## index into the plan's points, or -1 when nothing is selected.
signal point_selected(index: int)
signal status_changed(message: String)
## The stop at `index` needs its service edited; `added` when it was just added, so cancelling may
## take it out again (discard_point()).
signal service_requested(index: int, added: bool)

var _plan: RoutePlan
var _markers: RoadMarkerStore
## Railway mode (set_rail_points()): stops offered are rail stops, markers are these rail markers.
var _rail: bool = false
var _rail_markers: RailMarkerStore
var _stops: Dictionary
var _depots: Array[RoadDepotData]
## What the vehicle carries, for the row summaries (AUTO depends on it); null if unknown.
var _capacity: GoodsCapacity
## Target numbers in the same order as the items of the %Targets dropdown,
## so the dropdown index maps straight to the number a new point stores.
var _target_ids: Array[int] = []
## Showing a plan that is edited elsewhere (a line's route, see RouteDialog): the list stays, the
## controls for adding, moving, removing and editing points are hidden.
var _read_only: bool = false

## The route so far, one row per point.
@onready var _points: ItemList = %Points
## What kind of place to add next: stop, depot or marker.
@onready var _kind: OptionButton = %PointKind
## The concrete places of that kind.
@onready var _targets: OptionButton = %Targets


func _ready() -> void:
	# A new kind refills the target dropdown.
	_kind.item_selected.connect(_fill_point_choices)
	_points.item_selected.connect(_on_point_selected)
	_points.item_activated.connect(_request_service)
	%EditStop.pressed.connect(func() -> void: _request_service(_selected_point()))
	%AddPoint.pressed.connect(_add_point)
	%MoveUp.pressed.connect(_move_point.bind(-1))
	%MoveDown.pressed.connect(_move_point.bind(1))
	%RemovePoint.pressed.connect(_remove_point)


## Offer stops only, for vehicles that visit nothing else (trams: TramPlanExecutor refuses road
## markers and depots). Call before edit().
func set_stops_only() -> void:
	for index: int in range(_kind.item_count - 1, -1, -1):
		if _kind.get_item_id(index) != RoutePoint.Kind.STOP:
			_kind.remove_item(index)
	_kind.select(0)
	_kind.disabled = true


## Offer rail stops and rail markers, for railway trains (train routing step 5). `markers`: the rail
## markers the train may visit (the route dialog leaves out those on another gauge). Call before edit().
func set_rail_points(markers: RailMarkerStore) -> void:
	_rail = true
	_rail_markers = markers
	_kind.clear()
	_kind.add_item("Rail stop", RoutePoint.Kind.STOP)
	_kind.add_item("Rail marker", RoutePoint.Kind.RAIL_MARKER)
	_kind.select(0)
	_kind.disabled = false


## Show the plan without the controls to change it (true), or make it editable again (false). Call
## before edit() or between edits; the list keeps its points.
func set_read_only(read_only: bool) -> void:
	_read_only = read_only
	for control: Control in [_kind, _targets, %AddPoint, %Buttons]:
		control.visible = not read_only


func is_read_only() -> bool:
	return _read_only


## Starts editing a draft. Selects the first point, which emits point_selected.
func edit(plan: RoutePlan, markers: RoadMarkerStore, stops: Dictionary,
		depots: Array[RoadDepotData], capacity: GoodsCapacity = null) -> void:
	_plan = plan
	_markers = markers
	_stops = stops
	_depots = depots
	_capacity = capacity
	# Maps can have many stops; let the player type to find one.
	_targets.get_popup().allow_search = true
	_fill_point_choices(_kind.selected)
	refresh_points()


## Show another plan with the same stops, depots and markers as edit() was given (e.g. a line's
## route instead of the own-route draft). Selects its first point.
func show_plan(plan: RoutePlan) -> void:
	_plan = plan
	refresh_points()


## Lists the places of the chosen kind. The argument comes from the kind
## dropdown's item_selected signal; the selected kind is read from it directly.
func _fill_point_choices(_selection: int) -> void:
	_targets.clear()
	_target_ids.clear()
	match _kind.get_selected_id():
		RoutePoint.Kind.MARKER:
			if _markers != null:
				for marker: RoadMarkerData in _markers.markers:
					_offer_target(marker.num, "%s · %d" % [marker.marker_name, marker.num])
			if _target_ids.is_empty():
				status_changed.emit("No markers yet. On foot, open Build, then Road, and choose Place road marker while standing on a road.")
		RoutePoint.Kind.STOP:
			# stops holds rail and road stops; a road vehicle or tram visits road stops, a train rail ones.
			for id: int in _stops:
				var stop: AbstractStation = _stops[id]
				var fits: bool = (stop is RailStationData) if _rail else (stop is RoadStationData)
				if fits:
					_offer_target(id, "%s · stop %d" % [stop.get_display_name(), id])
		RoutePoint.Kind.RAIL_MARKER:
			if _rail_markers != null:
				for marker: RailMarkerData in _rail_markers.markers:
					_offer_target(marker.num, "%s · %d" % [marker.display_name(), marker.num])
			if _target_ids.is_empty():
				status_changed.emit("No rail markers yet. On foot, open Build, then Rail, and choose Place rail marker while standing on a track.")
		RoutePoint.Kind.DEPOT:
			for depot: RoadDepotData in _depots:
				_offer_target(depot.num, "%s · depot %d" % [depot.depot_name, depot.num])
	%AddPoint.disabled = _target_ids.is_empty()


func _offer_target(id: int, label: String) -> void:
	_target_ids.append(id)
	_targets.add_item(label)


## Appends the chosen place as the route's new last point and selects it. A stop starts on AUTO and
## asks for its service right away, so the player sees what it will do and can change it.
func _add_point() -> void:
	if _targets.selected < 0:
		return
	var point := RoutePoint.new()
	point.kind = _kind.get_selected_id() as RoutePoint.Kind
	point.target_num = _target_ids[_targets.selected]
	if point.kind == RoutePoint.Kind.STOP:
		point.service = EnumStopService.AUTO
	_plan.points.append(point)
	refresh_points(_plan.points.size() - 1)
	if point.kind == RoutePoint.Kind.STOP:
		service_requested.emit(_plan.points.size() - 1, true)


## Ask for the service of the stop at `index` (from "Edit stop" or a double-click). Other points
## have nothing to edit.
func _request_service(index: int) -> void:
	if _read_only:
		return
	if index >= 0 and index < _plan.points.size() and _plan.points[index].kind == RoutePoint.Kind.STOP:
		service_requested.emit(index, false)


## The edited point from the stop service dialog replaces the one at `index`.
func set_point(index: int, point: RoutePoint) -> void:
	if index >= 0 and index < _plan.points.size():
		_plan.points[index] = point
		refresh_points(index)


## Take out the point at `index` again: the player cancelled the service of a stop just added.
func discard_point(index: int) -> void:
	if index >= 0 and index < _plan.points.size():
		_plan.points.remove_at(index)
		refresh_points(mini(index, _plan.points.size() - 1))


## Moves the selected point one place up (-1) or down (+1); it stays selected.
func _move_point(direction: int) -> void:
	var index: int = _selected_point()
	var target: int = index + direction
	if index < 0 or target < 0 or target >= _plan.points.size():
		return
	var point: RoutePoint = _plan.points.pop_at(index)
	_plan.points.insert(target, point)
	refresh_points(target)


## Removes the selected point, along with its load/unload actions, and selects
## its neighbour.
func _remove_point() -> void:
	var index: int = _selected_point()
	if index >= 0:
		_plan.points.remove_at(index)
		refresh_points(mini(index, _plan.points.size() - 1))


## Index of the selected point, or -1.
func selected_index() -> int:
	return _selected_point()


func _selected_point() -> int:
	var selected: PackedInt32Array = _points.get_selected_items()
	return selected[0] if not selected.is_empty() else -1


## Readable name of a point, name first (RoutePoint.label()).
func point_label(point: RoutePoint) -> String:
	return point.label(_stops, _depots, _markers, _rail_markers)


## Rebuilds the numbered list from the draft and selects `selected` if it exists. Call it again when
## something AUTO depends on changes (e.g. repeating the route). Always emits point_selected.
func refresh_points(selected: int = 0) -> void:
	_points.clear()
	for index: int in range(_plan.points.size()):
		_points.add_item("%d. %s" % [index + 1, StopServicePresentation.point_row(_plan, index, _stops, _capacity, _depots, _markers, _rail_markers)])
	if selected >= 0 and selected < _plan.points.size():
		_points.select(selected)
	_refresh_edit_button()
	point_selected.emit(_selected_point())


func _on_point_selected(index: int) -> void:
	_refresh_edit_button()
	point_selected.emit(index)


## "Edit stop" works on a selected stop only.
func _refresh_edit_button() -> void:
	var index: int = _selected_point()
	%EditStop.disabled = index < 0 or _plan.points[index].kind != RoutePoint.Kind.STOP
