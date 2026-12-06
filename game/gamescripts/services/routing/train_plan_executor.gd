## Drives a railway train (a Train3D on railway track) along its RoutePlan (train routing step 4b,
## 2026-12-06). The visit order, servicing and passenger registration are shared with buses and trams
## (AbstractRoutePlanExecutor), the rail driving (switches set on the way, waiting for occupied ones,
## arriving) with trams (AbstractRailPlanExecutor). Red signals stop the train by themselves
## (TrainMovement.get_signal_authority()).
##
## This class finds the way over the railway network (RailsLoader.get_network_graph(), which turns
## round at track ends) as RailRouteSection, section by section:
##   - At a rail stop the train stands centred: its leading vehicle's centre is driven to
##     RailStopPlaces.targets_for() (step 1). It stops there even with nothing to do, as trains call at
##     stations.
##   - A rail marker is a waypoint: the train runs through it without stopping, its leading vehicle's
##     centre passing the marker's place.
##   - Reversing (in place, or at a track end on the way) is step 4c. Until then a section that needs it
##     stops the plan with a message saying so.
class_name TrainPlanExecutor extends AbstractRailPlanExecutor

#region Driving hooks
func _validate_start(vehicle: Node, plan: RoutePlan) -> String:
	var rails: RailsLoader = _rails()
	if rails == null:
		return "Railway network is unavailable."
	var train: Train3D = vehicle
	var front: TrackStopPoint = train.movement.front_point() if train.movement != null else null
	if front == null or front.track == null:
		return "The train is not on track."
	if front.track.infr_domain != EnumInfrDomain.RAIL:
		return "Only trains on railway track can drive railway route plans."
	return RailRouteSection.validate_plan(plan, rails.get_network_graph(), _stops(), rails.track_storage, rails.markers,
		RouteTransferService.capacity_of(train))

func _reach_point(vehicle: Node, point: RoutePoint) -> Reach:
	var train: Train3D = vehicle
	var rails: RailsLoader = _rails()
	var places: Array[TrackStopPoint] = _places_for(train, point)
	if rails == null or places.is_empty():
		stop(train, "Route point no longer exists.")
		return Reach.FAILED
	var front: TrackStopPoint = train.movement.front_point()
	if front == null:
		stop(train, "The train is not on track.")
		return Reach.FAILED
	for place: TrackStopPoint in places:
		if _is_at(front, place):
			_route = null
			_target = place
			return Reach.AT_POINT
	var section: RailRouteSection = RailRouteSection.plan(rails.get_network_graph(), front, null, places)
	if section == null:
		stop(train, "No rail path to point %d." % (current_point + 1))
		return Reach.FAILED
	if section.reversal_count() > 0:
		stop(train, "Point %d needs the train to reverse, which trains can't do on their own yet." % (current_point + 1))
		return Reach.FAILED
	_assign_route(train, section.path, section.target, point.kind == RoutePoint.Kind.STOP)
	status = _driving_status()
	return Reach.DRIVING

func _transit_mode() -> StringName:
	return EnumInfrDomain.RAIL

## Where a marker is, for the passenger route's section lengths (stops are placed by their interchange).
func _point_position(point: RoutePoint) -> Vector3:
	var rails: RailsLoader = _rails()
	if rails == null:
		return Vector3.INF
	var places: Array[TrackStopPoint] = RailStopPlaces.for_point(point, _stops(), rails.track_storage, rails.markers)
	return places[0].world_position() if not places.is_empty() else Vector3.INF

func _vehicle_noun() -> String:
	return "train"
#endregion

#region Train driving
static func _rails() -> RailsLoader:
	return Managers.rails if is_instance_valid(Managers.rails) else null

## Where the train's leading vehicle heads for at `point`: at a stop the targets that stand the whole
## train centred, at a marker the marker's places (passed, not stopped at).
func _places_for(train: Train3D, point: RoutePoint) -> Array[TrackStopPoint]:
	var rails: RailsLoader = _rails()
	var none: Array[TrackStopPoint] = []
	if rails == null:
		return none
	if point.kind == RoutePoint.Kind.STOP:
		var stop: RailStationData = _stops().get(point.target_num) as RailStationData
		return RailStopPlaces.targets_for(train, stop, rails.track_storage) if stop != null else none
	return RailStopPlaces.for_point(point, _stops(), rails.track_storage, rails.markers)
#endregion
