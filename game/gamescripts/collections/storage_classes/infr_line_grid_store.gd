## Answers "which roads or tracks are near here?" without going through all lines of the map.
##
## The map is divided into squares, and each square knows the lines that pass through it. A search then only looks at the
## few squares around a place. Every AbstractInfrLineStore keeps one for its lines, see AbstractInfrLineStore.near().
##
## Lives in memory only: everything in it follows from the lines, so a saved copy could only be outdated.
##
## Lines are entered late, on the next search. While a map loads or a curve is drawn, lines change many times in a row,
## and entering them each time would be wasted work.
class_name InfrLineGridStore extends RefCounted

## A square is this fraction of a Terrain3D tile wide, so squares and tiles share their borders: 32 m on a normal map.
const PARTS_PER_TILE: float = 8.0
## Used when no map is loaded, as in tests.
const DEFAULT_CELL_SIZE: float = 32.0
## A line is entered by points at most this many metres apart.
const STEP: float = 8.0

## Width of a square in metres. 0 until the first search, which takes it from the map.
var cell_size: float = 0.0

## Square -> the lines in it.
var _cells: Dictionary[Vector2i, Array] = {}
## Line -> its squares, to take it out again.
var _cells_of: Dictionary[AbstractInfrLine, Array] = {}
## Line -> when it was added. Searches answer in this order, like going through the store would.
var _order: Dictionary[AbstractInfrLine, int] = {}
var _next_order: int = 0
## Lines to enter (again) before the next search.
var _stale: Dictionary[AbstractInfrLine, bool] = {}


func size() -> int:
	return _order.size()


func add(line: AbstractInfrLine) -> void:
	if _order.has(line):
		return
	_order[line] = _next_order
	_next_order += 1
	_stale[line] = true
	line.shape_changed.connect(_on_shape_changed)


func remove(line: AbstractInfrLine) -> void:
	if not _order.has(line):
		return
	line.shape_changed.disconnect(_on_shape_changed)
	_take_out(line)
	_order.erase(line)
	_stale.erase(line)


func clear() -> void:
	for line: AbstractInfrLine in _order.keys():
		remove(line)


## All lines that come within `distance` metres of `position`, seen from above, and some that are a bit further away.
## So measure the exact distance to the ones returned. None that is near enough is ever missing.
func near(position: Vector3, distance: float) -> Array[AbstractInfrLine]:
	_enter_stale()
	var found: Array[AbstractInfrLine] = []
	# Half a step more: that is how far a line can be from the points it was entered by.
	var reach := Vector2.ONE * (maxf(distance, 0.0) + STEP / 2.0)
	var place := Vector2(position.x, position.z)
	var squares: Vector2 = ((place + reach) / cell_size).floor() - ((place - reach) / cell_size).floor() + Vector2.ONE
	# Looking far around (or at no real place): going through the lines is quicker than through all those squares.
	if not squares.is_finite() or squares.x * squares.y > maxf(_cells.size(), 64.0):
		found.assign(_order.keys())
		return found
	var first: Vector2i = _cell_at(place - reach)
	var last: Vector2i = _cell_at(place + reach)
	var seen: Dictionary[AbstractInfrLine, bool] = {}
	for x: int in range(first.x, last.x + 1):
		for z: int in range(first.y, last.y + 1):
			for line: AbstractInfrLine in _cells.get(Vector2i(x, z), []):
				seen[line] = true
	found.assign(seen.keys())
	found.sort_custom(func(a: AbstractInfrLine, b: AbstractInfrLine) -> bool: return _order[a] < _order[b])
	return found


func _cell_at(place: Vector2) -> Vector2i:
	return Vector2i((place / cell_size).floor())


func _on_shape_changed(line: AbstractInfrLine) -> void:
	_stale[line] = true


func _enter_stale() -> void:
	if cell_size <= 0.0:
		cell_size = _cell_size_of_map()
	for line: AbstractInfrLine in _stale.keys():
		_take_out(line)
		# Still without points: look again next time.
		if line.node_count() > 0:
			_enter(line)


func _enter(line: AbstractInfrLine) -> void:
	var curve: Curve3D = line.ensure_curve()
	var length: float = curve.get_baked_length()
	var steps: int = maxi(1, ceili(length / STEP))
	var cells: Dictionary[Vector2i, bool] = {}
	if curve.point_count > 0:
		for step: int in range(steps + 1):
			var point: Vector3 = curve.sample_baked(length * step / steps)
			cells[_cell_at(Vector2(point.x, point.z))] = true
	for cell: Vector2i in cells:
		_cells.get_or_add(cell, []).append(line)
	_cells_of[line] = cells.keys()
	# Last, because building the curve above reports a change itself.
	_stale.erase(line)


func _take_out(line: AbstractInfrLine) -> void:
	for cell: Vector2i in _cells_of.get(line, []):
		_cells[cell].erase(line)
		if _cells[cell].is_empty():
			_cells.erase(cell)
	_cells_of.erase(line)


static func _cell_size_of_map() -> float:
	var map: WorldMapScene = GlobalState.world_container as WorldMapScene if is_instance_valid(GlobalState.world_container) else null
	if map == null or not is_instance_valid(map.terrain):
		return DEFAULT_CELL_SIZE
	return map.terrain.region_size * map.terrain.vertex_spacing / PARTS_PER_TILE
