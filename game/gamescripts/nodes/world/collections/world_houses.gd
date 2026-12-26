@tool
@icon("res://assets/icons/icon_house_white.png")
class_name WorldResidences extends Node
## Root of a map's residences scene, world/<map>/mapscenes/residences_<map>.tscn: one folder per town with
## its houses. The world scene instances it. Houses are placed and moved in the world scene's EditorCache;
## saving there also creates the town folders and sorts the houses into them (ResidenceSceneStore).

const EDITOR_RESIDENCE = preload("res://game/gamescripts/nodes/structures/editor_residence_3d.gd")

@export_tool_button("Refresh Road Connections")
var refresh_road_connections: Callable = do_refresh_road_connections

func do_refresh_road_connections() -> void:
	var world: Node = world_scene if world_scene != null else get_parent()
	var roads: Array[RoadCurveCandidate] = ResidenceRoadConnector.prepare_editor_roads(ResidenceRoadConnector.editor_roads(world))
	var connected: int = 0
	for house: Node3D in houses:
		if house is EDITOR_RESIDENCE:
			house.road_connection = ResidenceRoadConnector.find_prepared(ResidenceRoadConnector.exit_for(house), roads)
			if house.road_connection != null:
				connected += 1
	if Engine.is_editor_hint():
		EditorInterface.mark_scene_as_unsaved()
	print("Residence road connections refreshed: %d connected" % connected)

@export var world_scene: WorldMapScene

## Collected from the children on every read. Not stored: as a saved property it wrote a second copy of every
## house into the map scene.
var houses: Array[Node3D]:
	get(): 
		var outer_res_blds: Array[Node3D] = []
		for outer_res_bld: Node in NodeTreeUtils.get_all_children(self):
			if outer_res_bld is Residence3D or outer_res_bld is EDITOR_RESIDENCE:
				outer_res_blds.append(outer_res_bld)
		return outer_res_blds

## Adds a folder for every town of the map that has none yet. Use it in the residences scene itself: in the
## world scene the new folders would be saved there instead.
@export_tool_button("Generate Town Folders")
var gen_folders = Callable(self, "do_generate_town_folders")

@export_group("Export")

@export_tool_button("Export To JSON")
var export_residences = Callable(self, "do_export_residences_to_json")

#region Tool Actions
func do_generate_town_folders() -> void:
	if EditorInterface.get_edited_scene_root() != self:
		push_warning("Open %s to generate its town folders there." % (scene_file_path.get_file() if not scene_file_path.is_empty() else "the residences scene"))
		return
	var result: EditorActionResult = ResidenceSceneStore.generate_town_folders(self)
	if not result.ok:
		push_warning(result.error)
		return
	if result.count > 0:
		EditorInterface.mark_scene_as_unsaved()
	print("Town folders added: %d" % result.count)

func do_export_residences_to_json():
	pass
#endregion
