@icon("res://assets/icons/nodes_3d/icon_depot.svg")
## View of a tram depot: a building at one end of a tram track, its entrance on the line end.
## Copied from RoadDepot3D; the scene still uses the road depot mesh until a tram depot mesh exists.
class_name TramDepot3D extends GameEntity3D

const SCENE_PATH = "res://assets/meshes/infr/tram/tram_depot/tram_depot.tscn"

@export_storage var depot: TramDepotData:
	get(): return self.entity as TramDepotData
	set(value): self.entity = value

#region Initialization
static func of(depot_obj: TramDepotData) -> TramDepot3D:
	var prefab: PackedScene = load(SCENE_PATH)
	var instanciated_container: TramDepot3D = prefab.instantiate()
	instanciated_container.depot = depot_obj
	instanciated_container.set_meta("depot", depot_obj)
	return instanciated_container
#endregion

## Place the depot entrance at the tram track's end with the building's +Z axis facing along the
## track, so the building stands beyond the line end. `curve` is in world coordinates (the tram track
## curve is a copy of the road's). Returns false when the curve or the depot end is unusable.
func align_to_track(curve: Curve3D) -> bool:
	if curve == null or not depot.has_valid_end():
		return false
	var length: float = curve.get_baked_length()
	if is_zero_approx(length):
		return false
	var from_start: bool = depot.is_at_start()
	var sample_distance: float = minf(0.5, length)
	var endpoint: Vector3 = curve.sample_baked(0.0 if from_start else length)
	var along_track: Vector3 = curve.sample_baked(sample_distance if from_start else length - sample_distance)
	var heading: Vector3 = along_track - endpoint
	heading.y = 0.0
	if heading.is_zero_approx():
		return false
	var facing: Basis = Basis.looking_at(heading, Vector3.UP, true)
	var entrance: Marker3D = $TrackEntrance
	global_transform = Transform3D(facing, endpoint - facing * entrance.position)
	return true
