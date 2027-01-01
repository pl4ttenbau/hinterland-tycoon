@icon("res://assets/icons/nodes_3d/icon_tram_track.svg")
@tool
## EditorTrams: holds one path per tram track of the map, read from world/<map>/jsondata/tram_tracks.json. It sits next
## to EditorRoads and EditorRails below EditorInfr.
##
## "Load Tram Tracks JSON" replaces the paths as an undoable action (WorldEditorObjects → EditorTramTracksStore), with
## the EditorObjects scene opened on its own. They are only a preview: a tram track is laid and removed with the buttons
## on its road. In game this node is removed, and the real rails are drawn instead.
class_name EditorTrams extends Node3D

const NODE_NAME: String = "EditorTrams"

@export_tool_button("Load Tram Tracks JSON")
var load_tram_tracks_json = Callable(self, "do_load_tram_tracks_json")

func do_load_tram_tracks_json() -> void:
	WorldEditorObjects.load_tram_tracks_from(self)

## The map's EditorTrams, or null.
static func find(world: Node) -> EditorTrams:
	return world.get_node_or_null("EditorInfr/" + NODE_NAME) as EditorTrams

## The map's EditorTrams. Created where it is missing, since it carries the button to load the tracks at all. Null only in
## a scene without EditorInfr.
static func ensure(world: Node) -> EditorTrams:
	var infr: Node = world.get_node_or_null("EditorInfr")
	if infr == null:
		return null
	var trams: EditorTrams = find(world)
	if trams == null:
		trams = EditorTrams.new()
		trams.name = NODE_NAME
		infr.add_child(trams)
		trams.owner = world
	return trams
