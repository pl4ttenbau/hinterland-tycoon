## A building the player can choose in the build picker: its name, scenes and price. What it is for is up to the
## subclasses: IndustryBuildingType, StationFacilityType.
@tool
class_name BuildableType extends Resource

@export var key: String

@export var display_name: String

## The building itself, with collision and a Constructable child.
@export_file("*.tscn") var scene_path: String

## A negative cost marks a building without construction configured.
@export var construction_cost: int = -1
## Only its model, for the preview while choosing a site.
@export_file("*.tscn") var preview_scene_path: String

## Optional picker image: preview.png in the building scene's folder.
func get_preview_img_path() -> String:
	return scene_path.get_base_dir().path_join("preview.png")
