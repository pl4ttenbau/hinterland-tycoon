@icon("res://assets/icons/icon_road_white.png")
@warning_ignore("missing_tool")
class_name RoadData extends AbstractInfrLine


@export var autosmooth: bool = true

@export var nodes: Array[RoadNode] = []
@export_storage var crosses: Array[RoadCross] = []

#region Initialization
func _init():
	super(EnumEntityType.ROAD)
	
static func of(_num: int, _type: String) -> RoadData:
	var inst := RoadData.new()
	inst.num = _num
	inst.infr_type_key = _type
	return inst
#endregion

## Fixed directions at the road's ends, pointing into the road (horizontal unit vectors), or ZERO to
## let smoothing choose. Set by RoadJoints where two roads meet, so both roads leave the shared node
## along one line and their square-cut mesh ends coincide instead of leaving a gap and an overlap.
## Runtime only, derived from the neighbouring roads: never exported or saved.
var start_heading: Vector3 = Vector3.ZERO
var end_heading: Vector3 = Vector3.ZERO

## Horizontal length of the end handle that carries each heading, in metres; 0 uses smoothing's own
## length (a third of the chord to the neighbouring node), capped at MAX_END_HANDLE. A shorter handle
## turns the road into the heading closer to the joint, so it swings out less (see RoadJoints).
var start_handle_length: float = 0.0
var end_handle_length: float = 0.0

## How far before each end the road's mesh stops, in metres, where it meets other roads; 0 for a
## free end. At a sharp corner a RoadCorner3D draws the gap along a rounded line (RoadCorner); at a
## crossing a RoadCrossing3D patch covers it (RoadCrossing). Vehicles turning between two such ends
## drive the rounded line (RoadVehicleRoute). The road's curve itself stays whole: routing, stops and
## offsets keep measuring along it. Set by RoadJoints; runtime only, never saved.
var start_corner_trim: float = 0.0
var end_corner_trim: float = 0.0

## How the road's texture lies along it, so it carries on across joints into the neighbouring roads
## instead of starting again at each road (RoadJoints.chain_textures()): the texture position, in
## metres, at the curve's start, and whether it counts down along the curve (a neighbour drawn the
## other way round). Runtime only, never saved; 0 and false for a road on its own.
var texture_offset: float = 0.0
var texture_reversed: bool = false

#region Nodes & Curve
func get_nodes() -> Array:
	return self.nodes

func _smooths_curve() -> bool:
	return self.autosmooth

## Apply start_heading/end_heading as end handles. Smoothing runs afterwards but keeps handles that
## are already set (InfrUtils.smooth_curve3d with preserve_existing_handles), so these survive.
## Without smoothing the authored handle is replaced too: the joint must win, or the gap comes back.
func _adjust_curve_handles(built: Curve3D) -> void:
	if built.point_count < 2:
		return
	if self.start_heading != Vector3.ZERO:
		built.set_point_out(0, _end_handle(built, 0, 1, self.start_heading, self.start_handle_length))
	if self.end_heading != Vector3.ZERO:
		var last: int = built.point_count - 1
		built.set_point_in(last, _end_handle(built, last, last - 1, self.end_heading, self.end_handle_length))

## Longest end handle a heading gets. The handle sets how far back from the joint the road turns
## into the shared direction, and the longer it is, the further the road swings out before the joint:
## a third of a 100 m segment would be 33 m. RoadJoints picks shorter ones; this caps the default.
const MAX_END_HANDLE: float = 8.0

## A handle at point `at` along `heading`, `length` metres long horizontally (0: as long as
## smoothing's own end handle, a third of the chord to the neighbour), never longer than that third
## or MAX_END_HANDLE, climbing with the chord's grade so the slope is unchanged.
static func _end_handle(built: Curve3D, at: int, neighbour: int, heading: Vector3, length: float) -> Vector3:
	var chord: Vector3 = built.get_point_position(neighbour) - built.get_point_position(at)
	var horizontal_chord: float = Vector2(chord.x, chord.z).length()
	if is_zero_approx(horizontal_chord):
		return Vector3.ZERO
	var horizontal: float = minf(horizontal_chord / 3.0, MAX_END_HANDLE)
	if length > 0.0:
		horizontal = minf(length, horizontal)
	return heading * horizontal + Vector3.UP * (chord.y * horizontal / horizontal_chord)

## Whether any end has a fixed heading (see RoadJoints).
func has_headings() -> bool:
	return self.start_heading != Vector3.ZERO or self.end_heading != Vector3.ZERO

## The texture position, in metres, at `distance` along the curve (see texture_offset).
func texture_at(distance: float) -> float:
	return self.texture_offset + (-distance if self.texture_reversed else distance)

## The corner trim at one end (see start_corner_trim).
func corner_trim(at_last: bool) -> float:
	return self.end_corner_trim if at_last else self.start_corner_trim

## Whether either end stops short for a sharp corner.
func has_corner_trims() -> bool:
	return self.start_corner_trim > 0.0 or self.end_corner_trim > 0.0
#endregion

#region Getters
func get_road_type() -> RoadType:
	if GameTypes.road_types.is_empty() and GameTypes.ensure_initialized() != OK:
		return null
	return GameTypes.get_road_type(self.infr_type_key)

#endregion

#region Helper-Methods
func _to_string() -> String:
	return "RoadWay_%d" % self.num
	
static func get_by_num(road_num: int) -> RoadData:
	return Managers.roads.storage.get_by_num(road_num)
#endregion
