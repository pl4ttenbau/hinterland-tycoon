## A track or road the player is drawing. Every click on the terrain adds a point, Backspace takes the last one away, and the
## green preview shows the finished curve. The first Enter places the line: it stays as it is, and the player can walk along it
## and look at it from all sides. Esc goes back to drawing. The second Enter builds and pays for it.
##
## For a new kind of line: extend this, override _begin(), _new_node(), _make_preview(), price() and build().
@icon("res://assets/icons/nodes_3d/icon_deco.svg")
@abstract
class_name PlannedLine extends BuildPlan

## The first Enter was pressed: clicks add no more points, and Enter builds.
var placed: bool = false
## What has been drawn so far; null before the first click. It is not registered anywhere, so nothing else knows it yet.
var line: AbstractInfrLine
var _preview: InfrLine3D
## Why it could not be built when the player last tried, or "".
var _problem: String = ""


func _ready() -> void:
	rejected.connect(_on_rejected)


func _exit_tree() -> void:
	super()
	_release_line()


#region For the kinds of lines
## The empty line with its first node. A line that starts where the player clicked puts the node at `clicked`; one that starts
## somewhere else, like a track at its junction, gets its second node there.
@abstract func _begin(clicked: Vector3) -> AbstractInfrLine

@abstract func _new_node(index: int, point: Vector3) -> AbstractInfrNode

## The view for `line`, not yet in the tree and without collisions.
@abstract func _make_preview() -> InfrLine3D

## What building it costs now, in DM.
@abstract func price() -> int

## Where the line runs for a click at `clicked` on the ground. Override to lift it, or to catch on to something nearby.
func _point_for(clicked: Vector3) -> Vector3:
	return clicked
#endregion


#region Drawing
func wants_clicks() -> bool:
	return not placed


func on_terrain_clicked(clicked: Vector3) -> void:
	if placed or not clicked.is_finite():
		return
	var point: Vector3 = _point_for(clicked)
	if line == null:
		line = _begin(point)
	var last: AbstractInfrNode = line.get_node_at(line.node_count() - 1)
	if not last.position.is_equal_approx(point):
		line.add_node(_new_node(line.node_count(), point), true)
	# A line with only its start has no curve to show yet.
	if _preview == null and segment_count() > 0:
		_preview = _make_preview()
		BuildPreview.tint_model(_preview)
		add_child(_preview)
	_problem = ""
	changed.emit()


## Takes the last point away, in the end the start too; then the next click starts afresh.
func undo() -> void:
	if placed or line == null:
		return
	if segment_count() > 1:
		line.remove_last_node()
	elif segment_count() == 1:
		# Only the start is left. The preview can't show a curve with a single point, so the curve isn't rebuilt either.
		_preview.free()
		_preview = null
		line.get_nodes().pop_back()
	else:
		_release_line()
	_problem = ""
	changed.emit()


## Spans between two points. 0 as long as there is nothing to build.
func segment_count() -> int:
	return maxi(0, line.node_count() - 1) if line != null else 0


func length() -> float:
	return line.curve.get_baked_length() if segment_count() > 0 else 0.0
#endregion


#region Keys
func confirm() -> void:
	if segment_count() == 0:
		rejected.emit("Click the terrain first to draw it.")
	elif not placed:
		placed = true
		_problem = ""
		changed.emit()
	else:
		super()


## Esc takes back one step: first the placing, then the whole plan.
func cancel() -> void:
	if not placed:
		super()
		return
	placed = false
	_problem = ""
	changed.emit()


func hint() -> String:
	if placed:
		return "Enter to build · Esc to change it"
	if segment_count() == 0:
		return "Click terrain to add points · Esc to cancel"
	return "Click terrain to add points · Backspace to undo · Enter to place · Esc to discard"
#endregion


## Why the last try to build failed, or a warning as soon as the company can't pay for what is drawn.
func details() -> String:
	if not _problem.is_empty():
		return _problem
	var company := CompanyData.current()
	return company.spending_error(price()) if company != null and segment_count() > 0 else ""


func _on_rejected(reason: String) -> void:
	_problem = reason
	changed.emit()


## The nodes refer back to their line, which would keep both alive for good.
func _release_line() -> void:
	if line != null:
		line.get_nodes().clear()
	line = null
