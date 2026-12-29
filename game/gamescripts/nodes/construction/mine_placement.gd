## Owns the preview and confirmation for one attempt to place a mine chosen in the build picker.
class_name MinePlacement extends BuildingPlacement

const RESOURCE_DIALOG := preload("res://scenes/ui/dialogs/build/mine_resource_dialog.tscn")
## Ground this rich makes as much as the mines on the map (industries.json). Hardly any place has more: painted stone and
## gravel have exactly this, coal and ore only exceed it at a few peaks (MineralGeology). The few that do make more.
const GOOD_RICHNESS: float = 0.5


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
	# Keep the output site-local because authored industries share their catalog recipes.
	var recipe: IndustryType = recipe_for(resource, richness, _definition as IndustryBuildingType)
	if recipe == null:
		return "Nobody knows how to mine %s." % ProspectDialog.resource_name(resource)
	var reserves: Array[MineralReserve] = Managers.prospecting.reserves_for_mine(Vector2(position.x, position.z), resource)
	if MineralReserve.total(reserves) <= 0.0:
		return "This mining area is worked out for %s." % ProspectDialog.resource_name(resource)

	var company := CompanyData.current()
	if company != null and not company.spend(dialog.construction_cost):
		return company.spending_error(dialog.construction_cost)

	var view: Industry3D = _building
	view.basis = _building_transform(placement).basis
	_building = null
	Managers.industries.place_runtime_industry(view, recipe, position, reserves)
	dialog.close_all()
	return ""


## What a mine for `resource` makes on ground with this `richness` (0 to 1); null when no industry mines it. Pace, workers,
## amount and the tools that speed it up come from the map's own mine in industries.json, so both kinds stay in line when
## those numbers are tuned. The quarry digs two goods; a mine for one of them makes as much as both together.
static func recipe_for(resource: String, richness: float, building: IndustryBuildingType) -> IndustryType:
	var model: IndustryType = _map_mine(resource)
	if model == null:
		return null
	var amount: float = 0.0
	for row: RecipeItem in model.produces:
		amount += row.amount
	var output: Array[RecipeItem] = [RecipeItem.new(resource, amount * richness / GOOD_RICHNESS)]
	var recipe := IndustryType.new("MINE", "%s mine" % ProspectDialog.resource_name(resource), building, model.workers, model.requires, output)
	recipe.batch_seconds = model.batch_seconds
	return recipe


## The catalog's industry that digs up `resource`: it needs nothing but optional goods, unlike the charcoal burner.
static func _map_mine(resource: String) -> IndustryType:
	for industry: IndustryType in GameTypes.industry_types:
		if industry.requires.all(func(row: RecipeItem) -> bool: return row.is_boost()) \
				and industry.produces.any(func(row: RecipeItem) -> bool: return row.good == resource):
			return industry
	return null


func _site_error(placement: Transform3D) -> String:
	if not is_instance_valid(Managers.industries):
		return "Industry construction is unavailable here."
	return super(placement)


func _finish(_result: Variant) -> void:
	queue_free()
