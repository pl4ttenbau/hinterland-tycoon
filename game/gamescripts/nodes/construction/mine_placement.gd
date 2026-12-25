## Owns the preview and confirmation for one attempt to place a mine chosen in the build picker.
class_name MinePlacement extends BuildingPlacement

const RESOURCE_DIALOG := preload("res://scenes/ui/dialogs/build/mine_resource_dialog.tscn")
const FULL_RICHNESS_BATCH: float = 4.0


static func start(world: WorldMapScene, selection: BuildChoice) -> bool:
	return MinePlacement.new().begin(world, selection)


func _services_ready() -> bool:
	return is_instance_valid(Managers.prospecting)


func _is_suitable(building: Node) -> bool:
	return building is Industry3D and _definition is IndustryBuildingType


func _on_site_changed(position: Vector3) -> void:
	var readings: Dictionary[String, float] = Managers.prospecting.readings_near(Vector2(position.x, position.z))
	var details: PackedStringArray = []
	for resource: String in readings:
		details.append("%s %s" % [ProspectDialog.resource_name(resource), ProspectDialog.richness_text(readings[resource])])
	_preview.set_site_detail("Unsurveyed" if details.is_empty() else "Survey · " + " · ".join(details))


func _on_placement_chosen(placement: Transform3D) -> void:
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
	view.basis = _building_transform(placement).basis
	_building = null
	Managers.industries.place_runtime_industry(view, recipe, position, reserves)
	dialog.close_all()
	return ""


func _site_error(placement: Transform3D) -> String:
	if not is_instance_valid(Managers.industries):
		return "Industry construction is unavailable here."
	return super(placement)


func _finish(_result: Variant) -> void:
	queue_free()
