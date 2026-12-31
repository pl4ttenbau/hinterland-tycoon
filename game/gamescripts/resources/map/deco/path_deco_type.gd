## One kind of decoration that repeats along a path: a fence, a wall or a quay. Read from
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
## A simpler version of it for the distance, exactly as long. Null if the mesh is light enough as it is.
var far_mesh: Mesh
## Where the far mesh takes over.
var far_from_metres: float
## Closes an open end, e.g. the last post of a fence whose tile has only one post. Null if not needed.
var end_piece: PackedScene
var end_piece_at: StringName = AT_START
var view_distance_metres: float
## From the ground to the top; for a level type from its foot to its top. Sizes the preview in the editor; the
## mesh itself is not scaled by it.
var height_metres: float
## For quay walls: the line is the TOP edge and the mesh hangs down from it. The whole line stays at the height
## of its first point, because a quay is level while the bank below it is not.
var level: bool = false

## How much of a line one tile takes, as PathMesh3D measures it: from the mesh's origin, even if its geometry
## starts later.
static func tile_length(tile: Mesh) -> float:
	var bounds: AABB = tile.get_aabb()
	return maxf(0.0, bounds.end.z) - minf(0.0, bounds.position.z)

func has_end_piece_at_start() -> bool:
	return self.end_piece != null and self.end_piece_at != AT_END

func has_end_piece_at_end() -> bool:
	return self.end_piece != null and self.end_piece_at != AT_START
