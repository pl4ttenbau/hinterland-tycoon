## Places a building for a station (StationFacilityType). It has to stand near a stop and joins the nearest station, which
## the preview names. Enter builds it at once; the price is known from the build picker.
class_name FacilityPlacement extends BuildingPlacement


static func start(world: WorldMapScene, selection: BuildChoice) -> bool:
	return FacilityPlacement.new().begin(world, selection)


func _services_ready() -> bool:
	return is_instance_valid(Managers.interchanges) and Managers.interchanges.is_loaded


func _is_suitable(building: Node) -> bool:
	return building is StationFacility3D and _definition is StationFacilityType


func _extra_rules() -> Array[Callable]:
	return [StationFacilityBuilder.near_station, _affordable]


## Better to hear it while choosing the site than after.
func _affordable(_site: BuildingSite) -> String:
	var company := CompanyData.current()
	return company.spending_error(_definition.construction_cost) if company != null else ""


## Also names the station, on every move and turn, as either can bring another one nearer.
func _site_error(placement: Transform3D) -> String:
	var station: InterchangeData = _station_at(placement)
	_preview.set_site_detail("For %s" % station.display_name() if station != null else "")
	return super(placement)


func _station_at(placement: Transform3D) -> InterchangeData:
	var site: BuildingSite = BuildingSite.of(_world, _building, _building_transform(placement))
	return StationFacilityBuilder.station_near(site) if site.problem.is_empty() else null


func _on_placement_chosen(placement: Transform3D) -> void:
	var station: InterchangeData = _station_at(placement)
	var problem: String = StationFacilityBuilder.build(_definition, _building, _building_transform(placement), station)
	if problem.is_empty():
		_building = null
	else:
		push_warning("The station facility was not built: %s" % problem)
	queue_free()
