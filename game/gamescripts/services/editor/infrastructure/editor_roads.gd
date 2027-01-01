@icon("res://assets/icons/nodes_3d/icon_road.svg")
@tool
## EditorRoads: holds the map's saved roads as reference lines (EditorInfrLine3D), one per record in
## world/<map>/jsondata/roads.json.
##
## Works like GeneratedRailLines: "Load Roads JSON" fills it (WorldEditorObjects → InfrJsonStore.load_world),
## and InfrJsonStore.reference_container_for finds it.
## The roads sit in plain group nodes by number, 50 in each (0__49, 50__99, ...). get_roads() finds
## them all.
##
## "Load Tram Tracks JSON" is here because tram tracks lie on roads. Their preview has a node of its own next to
## EditorInfr (EditorTramTracksStore), so loading the roads again leaves it alone.
class_name GeneratedRoadWays extends Node3D

@export_tool_button("Load Roads JSON")
var load_roads_json = Callable(self, "do_load_roads_json")
@export_tool_button("Load Tram Tracks JSON")
var load_tram_tracks_json = Callable(self, "do_load_tram_tracks_json")

func do_load_roads_json() -> void:
	WorldEditorObjects.load_lines_into(self, EnumInfrDomain.ROAD)

func do_load_tram_tracks_json() -> void:
	WorldEditorObjects.load_tram_tracks_from(self)

## The loaded roads, in order of their numbers. Use this instead of get_children(): they sit in groups of 50.
func get_roads() -> Array[EditorInfrLine3D]:
	var found: Array[EditorInfrLine3D] = EditorInfrLine3D.get_infr(self, EnumInfrDomain.ROAD)
	found.sort_custom(func(a: EditorInfrLine3D, b: EditorInfrLine3D) -> bool: return a.num < b.num)
	return found
