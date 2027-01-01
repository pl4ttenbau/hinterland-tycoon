## Placement tools offered in the build picker, as named constants instead of a numbered enum.
##
## Each value is a StringName equal to its constant name, so the build picker scene stores
## `tool = &"CREATE_STOP"` rather than a number that shifts when tools are added or removed.
## NONE marks a building choice. Behaviour per tool lives in BuildTools.
class_name EnumBuildTool extends RefCounted

const NONE := &"NONE"
const CREATE_STOP := &"CREATE_STOP"
const CONNECT_TRACKS := &"CONNECT_TRACKS"
const RAIL_SIGNAL := &"RAIL_SIGNAL"
const RAIL_MARKER := &"RAIL_MARKER"
const DRAW_ROAD := &"DRAW_ROAD"
const ROAD_MARKER := &"ROAD_MARKER"

const ALL: Array[StringName] = [NONE, CREATE_STOP, CONNECT_TRACKS, RAIL_SIGNAL, RAIL_MARKER, DRAW_ROAD, ROAD_MARKER]

static func is_valid(value: Variant) -> bool:
	return (value is String or value is StringName) and StringName(value) in ALL
