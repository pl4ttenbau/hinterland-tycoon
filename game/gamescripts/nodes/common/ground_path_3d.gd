## A line drawn on a map that lies on the ground: the base for everything that runs along the terrain
## without being infrastructure, like fences and walls (PathDeco3D) and later pole lines.
##
## There are two curves:
## - `curve`, inherited from Path3D, is what is drawn with Godot's curve tools and saved in the scene.
##   It has few points, and with Follow Ground on their heights do not matter.
## - `ground_curve` is calculated from it and never saved: the same line with a point at least every
##   metre, each at ground height (see GroundCurve). Subclasses build what they show along this one.
##
## Runs in the editor and in the game alike. In the editor it also follows sculpting of the terrain.
@tool
class_name GroundPath3D extends Path3D

## `ground_curve` was calculated anew; what is built along it has to be rebuilt.
signal ground_curve_changed()

## Off for the rare line that must not touch the ground, such as a wall on a bridge. Its points then keep
## the heights they were drawn at.
@export var follow_ground: bool = true:
	set(value):
		follow_ground = value
		request_update()

## Runs in a bend through the drawn points instead of turning a sharp corner at each. The drawn curve stays
## as it is, so this can be switched back. A point with handles of its own keeps them.
@export var smooth: bool = false:
	set(value):
		smooth = value
		request_update()

## Moves the drawn points onto the terrain. Only makes them easier to grab in the editor; the line itself
## is on the ground anyway. Not undoable, like the other editor tools: the map's history is in git.
@export_tool_button("Place On Ground", "ToolMove")
var place_on_ground = do_place_on_ground

## Calculated, in this node's own coordinates like `curve`. Empty before the first update.
var ground_curve: Curve3D = Curve3D.new()

var _update_requested: bool = false
## The terrain data this line listens to for sculpting.
var _watched_ground: Terrain3DData

## Connected here and not in _init(): a subclass with an _init() of its own would replace that one, and
## its line would silently stop following changes of the curve.
func _enter_tree() -> void:
	if not curve_changed.is_connected(request_update):
		curve_changed.connect(request_update)
	set_notify_transform(true)
	request_update()

func _exit_tree() -> void:
	_watch_ground(null)

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		request_update()

#region Ground curve
## Recalculate at the end of the frame, once however many changes there were: dragging, sculpting and
## loading a map report many in a row. While a map loads, this also waits until its terrain is there.
func request_update() -> void:
	if _update_requested or not is_inside_tree():
		return
	_update_requested = true
	_update.call_deferred()

func _update() -> void:
	_update_requested = false
	if not is_inside_tree():
		return
	var ground: Terrain3DData = _find_ground()
	_watch_ground(ground)
	# Without ground to follow, the points in between are made all the same, at the drawn heights.
	var height_at: Callable = _ground_height_at.bind(ground if follow_ground else null)
	if _is_level() and curve != null and curve.point_count > 0:
		var level_height: float = curve.get_point_position(0).y
		height_at = func(_point: Vector3) -> float: return level_height
	ground_curve = GroundCurve.follow(_smoothed_curve() if smooth else curve, height_at)
	_on_ground_curve_updated()
	ground_curve_changed.emit()

## A copy of the drawn curve with handles that make it bend like our roads and tracks.
func _smoothed_curve() -> Curve3D:
	if curve == null:
		return null
	var smoothed: Curve3D = curve.duplicate()
	# The size of a bend depends on the distances between the points. On the ground the drawn heights must not
	# count there, or Place On Ground would change where the line runs. So they are left out meanwhile.
	if follow_ground or _is_level():
		for index: int in range(curve.point_count):
			smoothed.set_point_position(index, curve.get_point_position(index) * Vector3(1, 0, 1))
	InfrUtils.smooth_curve3d(smoothed, true)
	for index: int in range(curve.point_count):
		smoothed.set_point_position(index, curve.get_point_position(index))
	return smoothed

## For subclasses: true keeps the whole line at the height of its first drawn point, whatever the ground and
## the other points do. Goes before Follow Ground.
func _is_level() -> bool:
	return false

## For subclasses: rebuild what is shown along `ground_curve`.
func _on_ground_curve_updated() -> void:
	pass

## The terrain of the map this line stands on. Null outside a map, e.g. in a scene opened on its own.
func _find_ground() -> Terrain3DData:
	var map: WorldMapScene = WorldUtils.owning_map(self) as WorldMapScene
	if map == null or not is_instance_valid(map.terrain):
		return null
	return map.terrain.data

## Ground height at a point of the curve, both in this node's coordinates. NaN where there is no terrain.
func _ground_height_at(point: Vector3, ground: Terrain3DData) -> float:
	if ground == null:
		return NAN
	var on_map: Vector3 = to_global(point)
	on_map.y = ground.get_surface_height(on_map)
	return to_local(on_map).y if is_finite(on_map.y) else NAN
#endregion

#region Sculpting
func _watch_ground(ground: Terrain3DData) -> void:
	if is_instance_valid(_watched_ground):
		if _watched_ground == ground:
			return
		_watched_ground.maps_edited.disconnect(_on_terrain_edited)
	_watched_ground = ground
	if ground != null:
		ground.maps_edited.connect(_on_terrain_edited)

func _on_terrain_edited(area: AABB) -> void:
	# One terrain point beyond the brush: the ground between two points is a blend of both.
	var map: WorldMapScene = WorldUtils.owning_map(self) as WorldMapScene
	var margin: float = map.terrain.vertex_spacing if map != null and is_instance_valid(map.terrain) else 1.0
	var edited := Rect2(area.position.x, area.position.z, area.size.x, area.size.z).grow(margin)
	if edited.intersects(_bounds_on_map(), true):
		request_update()

## The area this line covers, seen from above.
func _bounds_on_map() -> Rect2:
	var bounds := Rect2()
	for index: int in range(ground_curve.point_count):
		var on_map: Vector3 = to_global(ground_curve.get_point_position(index))
		var point := Vector2(on_map.x, on_map.z)
		bounds = Rect2(point, Vector2.ZERO) if index == 0 else bounds.expand(point)
	return bounds
#endregion

func do_place_on_ground() -> void:
	var ground: Terrain3DData = _find_ground()
	if ground == null or curve == null:
		push_warning("Place On Ground: %s has no curve or is not inside a world map with terrain." % name)
		return
	for index: int in range(curve.point_count):
		var point: Vector3 = curve.get_point_position(index)
		var height: float = _ground_height_at(point, ground)
		if is_finite(height):
			curve.set_point_position(index, Vector3(point.x, height, point.z))
