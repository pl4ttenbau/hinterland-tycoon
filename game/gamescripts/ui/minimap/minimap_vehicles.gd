## The player's vehicles on the minimap: a dot each, in the colour of the line it runs on. Not the one the player sits in,
## which is the arrow in the middle, and not those of industries. While the map is zoomed in, each has its name
## (names()); at speed the map shows so much that there would be only names.
class_name MinimapVehicles extends Control

const DOT_RADIUS: float = 4.5
const DOT_EDGE := Color("1b1712")
const DOT_EDGE_WIDTH: float = 1.5
## Names are written as long as the map is at most this many metres across: on foot, and up to nearly 20 km/h.
const NAMES_UP_TO_METRES: float = 450.0
## Seconds between two looks at which vehicles there are. Where they are is looked up for every frame.
const REFRESH_SECONDS: float = 1.0

var _vehicles: Array[Node3D] = []
## The one the player sits in, or null.
var _riding: Node3D = null
var _view := MinimapView.new()
var _since_refresh: float = REFRESH_SECONDS


func _process(delta: float) -> void:
	_since_refresh += delta
	if _since_refresh < REFRESH_SECONDS or not is_visible_in_tree():
		return
	_since_refresh = 0.0
	take(LineAssignment.route_vehicles())


## Show those of `vehicles` (RoadVehicle3D or Train3D) that belong to the player.
func take(vehicles: Array[Node]) -> void:
	_vehicles.clear()
	for vehicle: Node in vehicles:
		var whose := vehicle.get(&"owned_by") as OwnerData
		if whose != null and whose.is_player():
			_vehicles.append(vehicle as Node3D)


## Leave out `vehicle`, the one the player sits in (or null).
func follow(vehicle: Node3D) -> void:
	_riding = vehicle


func show_view(view: MinimapView) -> void:
	_view = view
	queue_redraw()


## The names to write, below the dots; none while zoomed out.
func names() -> Array[MinimapPlace]:
	var places: Array[MinimapPlace] = []
	if _view.metres_across > NAMES_UP_TO_METRES:
		return places
	for vehicle: Node3D in _shown():
		var named := MinimapPlace.of(null, position_of(vehicle), StopEraser.vehicle_name(vehicle))
		named.label_gap = DOT_RADIUS
		places.append(named)
	return places


func _draw() -> void:
	for vehicle: Node3D in _shown():
		var dot: Vector2 = size / 2.0 + _view.to_map(MinimapView.seen_from_above(position_of(vehicle)))
		draw_circle(dot, DOT_RADIUS + DOT_EDGE_WIDTH, DOT_EDGE, true, -1.0, true)
		draw_circle(dot, DOT_RADIUS, MinimapRouteLayer.colour_of(LineAssignment.line_of(vehicle)), true, -1.0, true)


## The vehicles that are on the map now. One may have been sold since the last look.
func _shown() -> Array[Node3D]:
	var shown: Array[Node3D] = []
	for vehicle: Variant in _vehicles:
		if not is_instance_valid(vehicle) or vehicle == _riding or not (vehicle as Node3D).is_inside_tree():
			continue
		var place: Vector2 = _view.to_map(MinimapView.seen_from_above(position_of(vehicle)))
		if place.length() <= _view.radius() - DOT_RADIUS:
			shown.append(vehicle)
	return shown


## A train is where its locomotive is: the Train3D itself stays where it was made.
static func position_of(vehicle: Node3D) -> Vector3:
	var train := vehicle as Train3D
	return train.locomotive.global_position if train != null and is_instance_valid(train.locomotive) else vehicle.global_position
