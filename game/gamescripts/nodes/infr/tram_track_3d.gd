@icon("res://assets/icons/nodes_3d/icon_road.svg")
## View of a tram track: the 12 m double-track tile repeated along the host road, on top of the road
## surface, and a U-turn endcap (6 m) at line ends without a depot.
##
## Unlike roads and rails, the Path3D does not show the line's own curve object: it gets a copy lifted
## to the road surface and shortened at each end to where the running tracks stop: by the endcap
## length at a line end (the U-turn or a depot takes over), by the fork clearance at a T (the fork's
## own tracks, TramConnector3D, take over), not at all where two roads join. The loader decides both
## trims and endcaps from the network, which knows the neighbours.
class_name TramTrack3D extends InfrLine3D

const SCENE_PATH := "res://assets/meshes/infr/tram/path_tram_track_1000mm.tscn"
const ENDCAP_MESH: Mesh = preload("res://assets/meshes/infr/tram/tracks_1000mm_u/tram_return_endcap_6m.obj")
const RAILS_MATERIAL: Material = preload("res://assets/meshes/infr/tram/tram_rails_material.tres")
## Length of the U-turn piece along the track. Its open ends lie at local z = ENDCAP_LENGTH, the loop
## closes towards z = 0. The running tracks trams drive on use the same length (TramTrackNetwork).
const ENDCAP_LENGTH: float = TramTrackNetwork.ENDCAP_LENGTH
## Spacing of the points of the shortened, lifted curve. Short enough to follow road bends closely.
const POINT_SPACING: float = 2.0

@export var tram_track: TramTrackData:
	set(value): self.bind_line(value)
	get(): return self.entity as TramTrackData

## How far before each end the tiles stop: where the running tracks stop (TramTrackNetwork.end_trim():
## the endcap length at a line end, the fork clearance at a T, 0 at a joint). Set before the track is
## bound (see of()).
var trim_start: float = 0.0
var trim_end: float = 0.0
## Ends that show the U-turn endcap mesh (line ends without a depot, see
## TramTracksLoader.shows_endcap()). Set before the track is bound.
var capped_start: bool = false
var capped_end: bool = false

#region Initialization
static func of(track: TramTrackData, start_trim: float, end_trim: float, cap_start: bool, cap_end: bool) -> TramTrack3D:
	var view: TramTrack3D = load(SCENE_PATH).instantiate()
	view.trim_start = start_trim
	view.trim_end = end_trim
	view.capped_start = cap_start
	view.capped_end = cap_end
	track.ensure_curve()
	view.tram_track = track
	return view

func _name_prefix() -> String:
	return "TramTrack"

func _assign_mesh_names(prefix: String, num: int) -> void:
	self.get_track_mesh().name = "%s_%d_Mesh" % [prefix, num]
#endregion

#region Shape
## Lift the curve to the road surface, cut the trims off both ends and place the endcaps. The tiles
## then end exactly where the running tracks end; the endcap, a depot or a fork's own tracks
## (TramConnector3D) take over from there.
func _show_curve(shown: Curve3D) -> void:
	if shown == null or shown.point_count < 2:
		return
	var height: float = self.surface_height()
	var length: float = shown.get_baked_length()
	var from: float = self.trim_start
	var to: float = length - self.trim_end
	# A track shorter than its trims shows no tiles (only its endcaps, if any).
	var has_straight: bool = to - from > 0.5
	var straight: Curve3D = TramTrack3D.lifted_section(shown, from, to, height) if has_straight else null
	self.get_track_mesh().visible = has_straight
	if has_straight:
		InfrUtils.fit_short_path_mesh(self.get_track_mesh(), straight)
		self.get_path_3d().curve = straight
	self._place_endcap("StartCap", self.capped_start, shown, 0.0, height)
	self._place_endcap("EndCap", self.capped_end, shown, length, height)

## Height of the host road's surface above its curve, where the rails lie.
func surface_height() -> float:
	var track: TramTrackData = self.tram_track
	return track.surface_height() if track != null else TramTrackData.DEFAULT_SURFACE_HEIGHT

## A copy of `curve` between two distances, as points every POINT_SPACING metres, raised by `height`.
static func lifted_section(curve: Curve3D, from: float, to: float, height: float) -> Curve3D:
	var section := Curve3D.new()
	var steps: int = maxi(1, ceili((to - from) / POINT_SPACING))
	for step: int in steps + 1:
		var offset: float = lerpf(from, to, float(step) / steps)
		section.add_point(curve.sample_baked(offset, true) + Vector3.UP * height)
	return section

## The endcap's open ends join the straight tiles ENDCAP_LENGTH inside the line; its loop lies at the
## line end. Local +z of the endcap therefore points from the line end into the line.
func _place_endcap(cap_name: String, wanted: bool, curve: Curve3D, at: float, height: float) -> void:
	var cap: MeshInstance3D = self.get_node_or_null(cap_name)
	if not wanted:
		if cap != null:
			cap.queue_free()
		return
	if cap == null:
		cap = MeshInstance3D.new()
		cap.name = cap_name
		cap.mesh = ENDCAP_MESH
		cap.material_override = RAILS_MATERIAL
		cap.layers = self.get_track_mesh().layers
		cap.visibility_range_end = self.get_track_mesh().visibility_range_end
		cap.visibility_range_end_margin = self.get_track_mesh().visibility_range_end_margin
		self.add_child(cap)
	# The same direction TramTrackNetwork builds the U-turn track along, so mesh and track agree.
	var inward: Vector3 = InfrUtils.direction_into(curve, at != 0.0)
	# Basis.looking_at points -z at its target, so look away from the line to get +z inward.
	cap.transform = Transform3D(Basis.looking_at(-inward, Vector3.UP),
		curve.sample_baked(at, true) + Vector3.UP * height)
#endregion

#region Children
func get_track_mesh() -> PathMesh3D:
	return self.get_child(1)

func get_endcaps() -> Array[MeshInstance3D]:
	var caps: Array[MeshInstance3D] = []
	for cap_name: String in ["StartCap", "EndCap"]:
		var cap: MeshInstance3D = self.get_node_or_null(cap_name)
		if cap != null and not cap.is_queued_for_deletion():
			caps.append(cap)
	return caps
#endregion
