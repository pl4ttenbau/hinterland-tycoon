## One kind of decoration that repeats along a path: a fence or a wall. Read from
## game/jsondata/path_deco_types.json by PathDecoTypeCatalog.
## @tool, because the editor shows path deco too and needs real instances of this class.
@tool
@icon("res://assets/icons/icon_path_deco_white.svg")
class_name PathDecoType extends Resource

## Values of "end_piece_at" in the JSON.
const AT_START := &"start"
const AT_END := &"end"
const AT_BOTH := &"both"
const END_PIECE_PLACES: Array[StringName] = [AT_START, AT_END, AT_BOTH]

var key: StringName
## Shown to people, e.g. in the editor.
var display_name: String
## The piece that is repeated, lying along its Z axis, with its materials already in it.
var mesh: Mesh
## Closes an open end, e.g. the last post of a fence whose tile has only one post. Null if not needed.
var end_piece: PackedScene
var end_piece_at: StringName = AT_START
var view_distance_metres: float
## From the ground to the top. Sizes the preview in the editor; the mesh itself is not scaled by it.
var height_metres: float

func has_end_piece_at_start() -> bool:
	return self.end_piece != null and self.end_piece_at != AT_END

func has_end_piece_at_end() -> bool:
	return self.end_piece != null and self.end_piece_at != AT_START
