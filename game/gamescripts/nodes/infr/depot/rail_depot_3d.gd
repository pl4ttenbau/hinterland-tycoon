@icon("res://assets/icons/nodes_3d/icon_depot.svg")
class_name RailDepot3D extends GameEntity3D

const SCENE_PATH = "uid://c8f1x2eykmxwk"

@export_storage var track: RailTrackData:
	get(): return RailTrackData.get_by_num(self.depot.track_num)

@export_storage var depot: RailDepotData:
	get(): return self.entity as RailDepotData
	set(value): self.entity = value

#region Initialization
static func of(depot_obj: RailDepotData) -> RailDepot3D:
	var prefab: PackedScene = preload(SCENE_PATH)
	var instanciated_container: RailDepot3D = prefab.instantiate()
	instanciated_container.depot = depot_obj
	instanciated_container.position = instanciated_container.get_pos_from_rail()
	instanciated_container.set_meta("depot", depot_obj)
	return instanciated_container
	
func adjust_rotation():
	var target_pos: Vector3
	if self.depot.track_pos == "START":
		target_pos = self.track.nodes[1].position
	else:
		var rot_target_node_index = self.track.get_end_node().index -1
		target_pos = self.track.get_rail_node(rot_target_node_index).position
	# The world origin is a valid target; look_at only fails when the target coincides with the depot.
	if not target_pos.is_equal_approx(self.global_position):
		self.look_at(target_pos)
#endregion
	
#region Depot Track Node Getters
func get_pos_from_rail() -> Vector3:
	var rail_node := self.depot.get_depot_rail_node()
	if !rail_node:
		Loggie.error("Cannot get depot position: neither at track START nor END")
		return Vector3.ZERO
	return rail_node.position
#endregion

## Clicked in the world (ClickableCollider): open the buy dialog of this depot (SpawnAction).
func on_click() -> bool:
	if depot == null:
		return false
	SignalBus.request_spawn_action.emit(depot.num)
	return true
