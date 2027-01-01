@icon("res://assets/icons/nodes_3d/icon_rail_track.svg")
@tool
## EditorRails: holds the map's saved rail tracks as reference lines (EditorInfrLine3D), one per record
## in world/<map>/jsondata/tracks.json.
##
## "Load Rails JSON" replaces them with the saved tracks as an undoable action (WorldEditorObjects →
## InfrJsonStore.load_world). It works only with the EditorObjects scene opened on its own. The node is
## found again through this type (InfrJsonStore.reference_container_for). A full save never writes them
## back; a single line can be written with its "Save Single" button.
##
## The tracks sit in plain group nodes by number, 50 in each (0__49, 50__99, ...); get_rail_tracks() finds them all.
class_name GeneratedRailLines extends Node3D

@export_tool_button("Load Rails JSON")
var load_rails_json = Callable(self, "do_load_rails_json")

func do_load_rails_json() -> void:
	WorldEditorObjects.load_lines_into(self, EnumInfrDomain.RAIL)

## The loaded rail tracks, in order of their numbers. Use this instead of get_children(): they sit in groups of 50.
func get_rail_tracks() -> Array[EditorInfrLine3D]:
	var found: Array[EditorInfrLine3D] = EditorInfrLine3D.get_infr(self, EnumInfrDomain.RAIL)
	found.sort_custom(func(a: EditorInfrLine3D, b: EditorInfrLine3D) -> bool: return a.num < b.num)
	return found
