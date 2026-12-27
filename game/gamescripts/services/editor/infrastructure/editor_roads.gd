@icon("res://assets/icons/nodes_3d/icon_road.svg")
@tool
## EditorRoads: holds the map's saved roads as reference lines (EditorInfrLine3D), one per record in
## world/<map>/jsondata/roads.json.
##
## Works like GeneratedRailLines: "Load Roads JSON" fills it (WorldEditorObjects → InfrJsonStore.load_world),
## and InfrJsonStore.reference_container_for finds it.
## Older scenes still hold their roads in "0__49"-style group nodes from the former generator; loading
## the JSON again replaces those with a flat list.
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
