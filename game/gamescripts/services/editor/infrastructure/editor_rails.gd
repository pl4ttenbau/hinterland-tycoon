@icon("res://assets/icons/nodes_3d/icon_rail_track.svg")
@tool
## EditorRails: holds the map's saved rail tracks as reference lines (EditorInfrLine3D), one per record
## in world/<map>/jsondata/tracks.json.
##
## "Load Rails JSON" replaces them with the saved tracks as an undoable action (WorldEditorObjects →
## InfrJsonStore.load_world). It works only with the EditorObjects scene opened on its own. The node is
## found again through this type (InfrJsonStore.reference_container_for). A full save never writes them
## back; a single line can be written with its "Save Single" button.
class_name GeneratedRailLines extends Node3D

@export_tool_button("Load Rails JSON")
var load_rails_json = Callable(self, "do_load_rails_json")

func do_load_rails_json() -> void:
	WorldEditorObjects.load_lines_into(self, EnumInfrDomain.RAIL)
