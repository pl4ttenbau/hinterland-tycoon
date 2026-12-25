## Owns the preview and confirmation for one attempt to place a mine chosen in the build picker.
class_name MinePlacement extends Node

const RESOURCE_DIALOG := preload("res://scenes/ui/dialogs/build/mine_resource_dialog.tscn")
const FULL_RICHNESS_BATCH: float = 4.0

var _world: WorldMapScene
var _building: Industry3D
var _definition: IndustryBuildingType


static func start(world: WorldMapScene, selection: BuildChoice) -> bool:
	if not is_instance_valid(world) or not is_instance_valid(world.terrain) \
			or not is_instance_valid(Managers.construction) or not is_instance_valid(Managers.prospecting):
		return false
	var placement := MinePlacement.new()
	placement._world = world
	world.add_child(placement)
	placement._start_preview(selection)
	return true


func _start_preview(selection: BuildChoice) -> void:
	if not _can_open_dialog():
		queue_free()
		return
	var building: Node = selection.building.instantiate()
	var model: Node = selection.preview.instantiate()
	if not building is Industry3D or not model is Node3D:
		building.free()
		model.free()
		queue_free()
		return

	_building = building
	_definition = selection.definition
	var preview := BuildPreview.new()
	preview.terrain = _world.terrain
	preview.construction = Managers.construction
	preview.model = model
	preview.model.transform = selection.model_transform
	preview.validate_site = _site_error
	preview.site_changed.connect(_show_survey.bind(preview))
	preview.closed.connect(_preview_closed.bind(preview), CONNECT_ONE_SHOT)
	add_child(preview)


func _show_survey(position: Vector3, preview: BuildPreview) -> void:
	var readings: Dictionary[String, float] = Managers.prospecting.readings_near(Vector2(position.x, position.z))
	var details: PackedStringArray = []
	for resource: String in readings:
		details.append("%s %s" % [ProspectDialog.resource_name(resource), ProspectDialog.richness_text(readings[resource])])
	preview.set_site_detail("Unsurveyed" if details.is_empty() else "Survey · " + " · ".join(details))


func _preview_closed(result: Variant, preview: BuildPreview) -> void:
	# Keep the same handoff for confirmation. The selected placement stays fixed through this stage.
	if result is Transform3D:
		preview.tree_exited.connect(_open_resource_dialog.bind(result), CONNECT_ONE_SHOT | CONNECT_DEFERRED)
	else:
		queue_free()


func _open_resource_dialog(placement: Transform3D) -> void:
	if not _can_open_dialog():
		queue_free()
		return
	var dialog := RESOURCE_DIALOG.instantiate() as MineResourceDialog
	# Use the exact selected location. A nearby survey is only a preview of the site.
	dialog.construction_cost = _definition.construction_cost
	dialog.readings = Managers.prospecting.get_traces_at_pos(Vector2(placement.origin.x, placement.origin.z))
	dialog.on_submit = _build_mine.bind(placement, dialog)
	dialog.closed.connect(_finish, CONNECT_ONE_SHOT)
	add_child(dialog)


## The resource dialog's submit handler. Returns why the mine cannot be built,
## or "" after building it and closing the dialog.
func _build_mine(resource: String, placement: Transform3D, dialog: MineResourceDialog) -> String:
	var position: Vector3 = placement.origin
	var problem: String = _site_error(placement)
	if not problem.is_empty():
		return problem
	var richness: float = dialog.readings.get(resource, 0.0)
	if richness <= 0.0 or not GameTypes.resource_types.has(resource):
		return "Choose an available resource."
	var reserves: Array[MineralReserve] = Managers.prospecting.reserves_for_mine(Vector2(position.x, position.z), resource)
	if MineralReserve.total(reserves) <= 0.0:
		return "This mining area is worked out for %s." % ProspectDialog.resource_name(resource)

	var company := CompanyData.current()
	if company != null and not company.spend(dialog.construction_cost):
		return company.spending_error(dialog.construction_cost)

	# Keep the output site-local because authored industries share their catalog recipes.
	var recipe := IndustryType.new("MINE", "%s mine" % ProspectDialog.resource_name(resource), _definition, 20)
	recipe.produces.append(TransformedGood.new(resource, FULL_RICHNESS_BATCH * richness))
	var view: Industry3D = _building
	_building = null
	view.basis = placement.basis * view.basis
	Managers.industries.place_runtime_industry(view, recipe, position, reserves)
	dialog.close_all()
	return ""


func _site_error(placement: Transform3D) -> String:
	if not is_instance_valid(Managers.industries) or not is_instance_valid(Managers.construction) \
			or not is_instance_valid(Managers.prospecting) or not is_instance_valid(_building):
		return "Industry construction is unavailable here."
	return Managers.construction.site_error(_world, _building, Transform3D(placement.basis * _building.basis, placement.origin))


func _can_open_dialog() -> bool:
	return _world == GlobalState.world_container and is_instance_valid(_world.terrain) \
		and is_instance_valid(Managers.construction) and is_instance_valid(Managers.prospecting) \
		and UiState.current_diag == null and not UiState.in_main_menu


func _finish(_result: Variant) -> void:
	queue_free()


func _exit_tree() -> void:
	if is_instance_valid(_building):
		_building.free()
