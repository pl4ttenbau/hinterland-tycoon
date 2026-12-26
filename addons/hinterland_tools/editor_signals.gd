@tool
## Plugin-owned signals shared by editor toolbar, viewport tools and cache actions.
class_name HinterlandEditorSignals extends Node

static var instance: Node

## Cache Inspector actions request persistence; the plugin owns the handler.
signal infrastructure_save_requested(cache: Node3D, domain: StringName)
## A single line's "Save Single" button: write just that line's record, adding or replacing it.
signal infrastructure_line_save_requested(line: Node3D)
## A road line's "Add Tram Track" / "Remove Tram Track" button: change that road's entry in tram_tracks.json.
signal tram_track_change_requested(line: Node3D, add: bool)

## The cache's "Save Residences" button: write its houses into the map's residences scene.
signal residences_save_requested(cache: Node3D)
## A house's "Edit In Cache" button: put an editable copy of it into the cache.
signal residence_edit_requested(house: Node3D)
## A house's "Assign Nearest Town" button: set its placed_town_num from the houses around it.
signal residence_town_requested(house: Node3D)
## A house's "Place On Ground" button: move it straight down or up onto the map's terrain.
signal residence_ground_requested(house: Node3D)

func _enter_tree() -> void:
	instance = self

func _exit_tree() -> void:
	if instance == self:
		instance = null

## Emitted by map-editing tools after a terrain click has been resolved in world space.
signal terrain_clicked(position: Vector3)
