@icon("res://assets/icons/nodes_3d/icon_station.svg")
@tool
## EditorStops: holds one sign per rail and road stop of the map, read from world/<map>/jsondata/interchanges.json.
##
## Works like GeneratedRoadWays: "Load Stop Labels JSON" replaces the signs as an undoable action
## (WorldEditorObjects → EditorStopLabelsStore.load_world), with the EditorObjects scene opened on its own. The
## signs are only for the editor: in game this node is removed, and the real stops bring their own signs.
class_name EditorStops extends Node3D

## Name of this node directly below the EditorObjects root, one per map.
const NODE_NAME: String = "EditorStops"

@export_tool_button("Load Stop Labels JSON")
var load_stop_labels_json = Callable(self, "do_load_stop_labels_json")

func do_load_stop_labels_json() -> void:
	WorldEditorObjects.load_stop_labels_from(self)

## The map's EditorStops. Created where it is missing, since it carries the button to load the stops at all. In older
## scenes it is a plain Node3D; that one gets this script and keeps its signs.
static func ensure(world: Node) -> EditorStops:
	var node: Node = world.get_node_or_null(NODE_NAME)
	if node == null:
		node = EditorStops.new()
		node.name = NODE_NAME
		world.add_child(node)
		node.owner = world
	elif not node is EditorStops:
		node.set_script(load("res://game/gamescripts/services/editor/infrastructure/editor_stops.gd"))
	return node as EditorStops
