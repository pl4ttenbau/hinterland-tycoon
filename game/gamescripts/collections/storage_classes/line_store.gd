## Every transit line of the running game (TransitLine), published as Managers.lines by the world
## services for one session. Hands out line numbers, keeps names unique and tells who uses a stop.
##
## A Resource, not a Node service: it only holds data and has nothing to process or place. The
## world services make a fresh one per session (WorldServicesCoordinator), so a new game starts
## without lines.
##
## Typical use:
## - the Line Manager (later step) creates a line with create(), renames it after checking
##   name_error(), edits its plan in place and removes it with remove();
## - lists show get_all() or of_mode() and listen to line_added / line_removed;
## - StopEraser asks users_of_stop() before a stop goes.
class_name LineStore extends Resource

signal line_added(line: TransitLine)
signal line_removed(line: TransitLine)
## A line's name (or later other details shown in lists) changed.
signal line_changed(line: TransitLine)

## Line number -> line, in creation order (numbers only grow, so that is number order too).
var _by_num: Dictionary[int, TransitLine] = {}
## The last number handed out. Not reused after a removal, so a number always means one line.
var _last_num: int = 0


## A new line for vehicles of `mode` (EnumInfrDomain ROAD or TRAM) on `plan` (a fresh empty plan when
## null), named `line_name` ("" means "Line <num>"). Check name_error() first; create() takes the name
## as given.
func create(mode: StringName, plan: RoutePlan = null, line_name: String = "") -> TransitLine:
	var line := TransitLine.new()
	_last_num += 1
	line.num = _last_num
	line.mode = mode
	line.line_name = line_name.strip_edges()
	line.color = LineColors.for_number(line.num)
	if plan != null:
		line.plan = plan
	_by_num[line.num] = line
	line_added.emit(line)
	return line


## Rename line `num` to `line_name` (trimmed). Returns "" on success, else why not (name_error(), or
## no such line); nothing changes then.
func rename(num: int, line_name: String) -> String:
	var line: TransitLine = _by_num.get(num)
	if line == null:
		return "The line is no longer available."
	var error: String = name_error(line_name, num)
	if not error.is_empty():
		return error
	line.line_name = line_name.strip_edges()
	line_changed.emit(line)
	return ""


## Give line `num` the colour `colour` (opaque). Returns whether there was such a line.
func set_color(num: int, colour: Color) -> bool:
	var line: TransitLine = _by_num.get(num)
	if line == null:
		return false
	line.color = Color(colour, 1.0)
	line_changed.emit(line)
	return true


## Remove line `num`. Returns whether there was one.
func remove(num: int) -> bool:
	var line: TransitLine = _by_num.get(num)
	if line == null:
		return false
	_by_num.erase(num)
	line_removed.emit(line)
	return true


func get_by_num(num: int) -> TransitLine:
	return _by_num.get(num)


## All lines, in number order.
func get_all() -> Array[TransitLine]:
	var lines: Array[TransitLine] = []
	lines.assign(_by_num.values())
	return lines


## The lines for vehicles of `mode`, in number order.
func of_mode(mode: StringName) -> Array[TransitLine]:
	return get_all().filter(func(line: TransitLine) -> bool: return line.mode == mode)


func size() -> int:
	return _by_num.size()


## Why `line_name` can't name a line, or "" when it can. Names compare without case and surrounding
## spaces, and the default names count too, so "line 2" can't be given to another line while line 2
## goes by its default. `except_num` is the line being renamed, which may keep its own name.
func name_error(line_name: String, except_num: int = 0) -> String:
	var wanted: String = line_name.strip_edges()
	if wanted.is_empty():
		return "Give the line a name."
	for line: TransitLine in _by_num.values():
		if line.num != except_num and line.display_name().to_lower() == wanted.to_lower():
			return "%s already exists." % line.display_name()
	return ""


## The lines whose route visits stop `stop_num`, in number order.
func users_of_stop(stop_num: int) -> Array[TransitLine]:
	return get_all().filter(func(line: TransitLine) -> bool: return line.references_stop(stop_num))
