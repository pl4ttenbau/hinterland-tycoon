## Building a facility at a station and tearing it down: which station it belongs to, paying for it and putting it up.
class_name StationFacilityBuilder extends RefCounted

## At most this far from a stop to its walls, in metres. More than a new stop may be away to join (StationReach.JOIN_METRES),
## because a station house needs space that is seldom right at the platform.
const STATION_RADIUS: float = 50.0


## The station a building at `site` would belong to: the one with the nearest stop, or null if none is near enough.
static func station_near(site: BuildingSite) -> InterchangeData:
	var nearest: InterchangeData = null
	var shortest: float = STATION_RADIUS
	if not is_instance_valid(Managers.interchanges):
		return null
	for station: InterchangeData in Managers.interchanges.interchanges:
		for stop: AbstractStation in station.stops:
			var distance: float = site.distance_to(stop.position)
			if distance <= shortest and (nearest == null or distance < shortest):
				shortest = distance
				nearest = station
	return nearest


## Site rule (SiteRules): a facility needs a station.
static func near_station(site: BuildingSite) -> String:
	return "" if station_near(site) != null else "There is no stop within %d m." % roundi(STATION_RADIUS)


## Charges the company and puts `building` up at `placement`, for `station`. Returns why it can't, or "". Whether the
## site is free is checked before (ConstructionManager.site_error()).
static func build(type: StationFacilityType, building: StationFacility3D, placement: Transform3D, station: InterchangeData) -> String:
	if not is_instance_valid(Managers.interchanges) or station == null:
		return "Station services are no longer available."
	var company := CompanyData.current()
	if company != null and not company.spend(type.construction_cost):
		return company.spending_error(type.construction_cost)
	# Below the interchanges, so that it goes with them when the session ends.
	Managers.interchanges.add_child(building)
	building.global_transform = placement
	building.open(type, station)
	_update_catchments(type, station)
	return ""


## The buildings of `station`, in the order they were built.
static func facilities_of(station: InterchangeData) -> Array[StationFacility3D]:
	var found: Array[StationFacility3D] = []
	if station == null or not is_instance_valid(Managers.interchanges):
		return found
	for child: Node in Managers.interchanges.get_children():
		var facility := child as StationFacility3D
		if facility != null and facility.station == station:
			found.append(facility)
	return found


## Tear `facility` down. No refund, like a stop. People and goods that no longer find room stay
## (InterchangeData.remove_benefit()).
static func remove(facility: StationFacility3D) -> void:
	# It forgets its station when it leaves the tree.
	var station: InterchangeData = facility.station
	# Out of the tree at once, which ends its benefit; queue_free() alone would only do that after this frame.
	if facility.get_parent() != null:
		facility.get_parent().remove_child(facility)
	facility.queue_free()
	_update_catchments(facility.type, station)


## Its platforms reach further now, or no longer: connect homes and industries again. Not for a station that has just
## lost its last stop; StopEraser does that itself.
static func _update_catchments(type: StationFacilityType, station: InterchangeData) -> void:
	if station == null or station.stops.is_empty() or maxf(type.benefit.passenger_reach, type.benefit.cargo_reach) <= 0.0:
		return
	if is_instance_valid(Managers.world_services):
		Managers.world_services.reconnect_catchments()
