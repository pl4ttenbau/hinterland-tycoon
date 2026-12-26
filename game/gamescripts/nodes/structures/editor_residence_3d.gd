@tool
@icon("res://assets/icons/nodes_3d/icon_residence_editor.svg")
class_name EditorResidence3D extends Node3D

## Authoring data only. Children contain the shared model and optional Door marker.
@export var placed_res_bld_type: String
@export var placed_town_num: int
@export var road_connection: RoadConnection

## Puts an editable copy of this saved house into the map's EditorCache, where it can be moved and snapped to
## the terrain. The cache's "Save Residences" button writes it back.
@export_tool_button("Edit In Cache")
var edit_in_cache = Callable(self, "do_edit_in_cache")

func do_edit_in_cache() -> void:
	var bus: Node = HinterlandEditorSignals.instance
	if not is_instance_valid(bus):
		push_warning("Enable HinterlandTools to edit residences.")
		return
	bus.residence_edit_requested.emit(self)

## Sets Placed Town Num to the town of the nearest other house. Works on houses in the EditorCache.
@export_tool_button("Assign Nearest Town")
var assign_nearest_town = Callable(self, "do_assign_nearest_town")

func do_assign_nearest_town() -> void:
	var bus: Node = HinterlandEditorSignals.instance
	if not is_instance_valid(bus):
		push_warning("Enable HinterlandTools to assign a town.")
		return
	bus.residence_town_requested.emit(self)

## Moves the house straight down (or up) onto the terrain. Works on houses in the EditorCache.
@export_tool_button("Place On Ground", "ToolMove")
var place_on_ground = Callable(self, "do_place_on_ground")

func do_place_on_ground() -> void:
	var bus: Node = HinterlandEditorSignals.instance
	if not is_instance_valid(bus):
		push_warning("Enable HinterlandTools to place residences on the ground.")
		return
	bus.residence_ground_requested.emit(self)

## Replace only the runtime instance; preserve authored children and their overrides.
func create_runtime() -> Residence3D:
	if Engine.is_editor_hint() or not is_inside_tree():
		return null
	var residence := Residence3D.new()
	residence.name = self.name
	residence.transform = self.transform
	residence.visible = self.visible
	residence.placed_res_bld_type = self.placed_res_bld_type
	residence.placed_town_num = self.placed_town_num
	self.replace_by(residence, true)
	self.queue_free()
	return residence
