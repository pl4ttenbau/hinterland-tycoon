## Offers one building, here an industry; BuildFacilityButton offers those for stations. Its preview is an optional preview.png next to
## the building scene, so adding one needs no scene change here.
class_name BuildOptionButton extends BuildPickerOption

@export var building_key: String

var _definition: BuildableType
var _building_scene: PackedScene
var _preview_scene: PackedScene
var _model_transform := Transform3D.IDENTITY


func _ready() -> void:
	_definition = _find_definition()
	if _definition == null or _definition.construction_cost < 0:
		hide()
		return
	_building_scene = load(_definition.scene_path) as PackedScene
	_preview_scene = load(_definition.preview_scene_path) as PackedScene
	if _building_scene == null or _preview_scene == null:
		hide()
		return

	# Read local geometry off-tree so the live building's callbacks do not run.
	var building: Node = _building_scene.instantiate()
	var component := Constructable.find_on(building)
	var footprint: CollisionShape3D = component.placement_collision_shape if component != null else null
	if footprint == null or footprint.shape == null:
		_preview_scene = null
		hide()
	else:
		text = "%s  ·  %s" % [_definition.display_name, DecimalStringHelper.money(_definition.construction_cost)]
		if component.visual_model != null:
			_model_transform = component.visual_model.transform
	building.free()


## Override for buildings from another catalog. Null hides the button.
func _find_definition() -> BuildableType:
	return GameTypes.industry_buildings.get(building_key)


func _on_pressed() -> void:
	if _preview_scene != null:
		choice_selected.emit(BuildChoice.of_building(_definition, _building_scene, _preview_scene, _model_transform))


func preview_image() -> Texture2D:
	if _definition == null:
		return null
	var path: String = _definition.get_preview_img_path()
	return load(path) as Texture2D if ResourceLoader.exists(path) else null


func preview_title() -> String:
	return _definition.display_name if _definition != null else text


func preview_details() -> String:
	return "Construction cost: %s" % DecimalStringHelper.money(_definition.construction_cost) if _definition != null else ""
