@icon("res://assets/icons/nodes_3d/icon_depot.svg")
## View of a tram depot: a building over the U-turn at one end of a tram track, its entrance where the
## running tracks start, so trams seem to turn round inside it.
## Copied from RoadDepot3D; the scene still uses the road depot mesh until a tram depot mesh exists.
class_name TramDepot3D extends AbstractDepot3D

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

## Place the depot over the U-turn at its tram track's end: the entrance where the running tracks
## start (TramTrackNetwork.ENDCAP_LENGTH inside the line end), the building's +Z axis facing into the
## line, so the building covers the U-turn and trams seem to turn round inside it. No endcap mesh is
## drawn there (TramTracksLoader.shows_endcap()). `curve` is in world coordinates (the tram track curve
## is a copy of the road's). Returns false when the curve or the depot end is unusable.
func align_to_track(curve: Curve3D) -> bool:
	if curve == null or not depot.has_valid_end():
		return false
	var length: float = curve.get_baked_length()
	if is_zero_approx(length):
		return false
	var from_start: bool = depot.is_at_start()
	var inside: float = minf(TramTrackNetwork.ENDCAP_LENGTH, length)
	var endpoint: Vector3 = curve.sample_baked(inside if from_start else length - inside, true)
	# Measured over the whole U-turn stretch, so the building lines up with it.
	return place_entrance($TrackEntrance, endpoint, InfrUtils.direction_into(curve, not from_start, inside, true))

## Clicked in the world (ClickableCollider): open the buy dialog of this depot (SpawnAction).
func on_click() -> bool:
	if depot == null:
		return false
	SignalBus.request_tram_vehicle_spawn.emit(depot)
	return true
