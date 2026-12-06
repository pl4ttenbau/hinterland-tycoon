## Where a train on automatic driving stands at a rail stop (train routing step 1, 2026-12-06).
##
## A train stands centred on the stop: the middle of the whole train is level with the stop's place on
## its track (RailStationData.anchor). Rail stops serve both directions, so there is one place per
## direction of travel, on the stop's own track. That differs from trams (TramTrackNetwork.stop_points()),
## whose stops lie beside the road and whose double track is driven one way per running track.
##
## TrainMovement brakes the *leading vehicle's centre* onto its stop target, not the train's middle. So
## the place a train drives to is the centre place moved ahead by lead_distance(): half the train,
## minus half its leading vehicle. A single tram or railcar has a lead distance of 0.
##
## Static: places are worked out from the stop and its track whenever they are needed, nothing is kept.
class_name RailStopPlaces extends RefCounted


## Where the middle of a train stands at `stop`, once per direction of travel (node order first). Empty
## when the stop's track is not in `tracks`, has no curve, or the stop's anchor is not on it.
static func centres(stop: RailStationData, tracks: AbstractInfrLineStore) -> Array[TrackStopPoint]:
	var places: Array[TrackStopPoint] = []
	var track: RailTrackData = tracks.find(stop.track_num) as RailTrackData if stop != null and tracks != null else null
	if track == null or stop.anchor == null or not stop.anchor.is_valid_on(track):
		return places
	if track.curve == null:
		track.build_curve()
	var along: float = stop.anchor.curve_offset(track)
	for travel: Enums.PathDirection in [Enums.PathDirection.TRACK_NODES_INCREASE, Enums.PathDirection.TRACK_NODES_DECREASE]:
		places.append(TrackStopPoint.of(track, along, travel))
	return places


## How far ahead of a train's middle its leading vehicle's centre is: half the train minus half the
## leading vehicle. Never negative (a train of one vehicle, or lengths not known yet).
static func lead_distance(train_length: float, lead_half_length: float) -> float:
	return maxf(0.0, train_length * 0.5 - lead_half_length)


## The same for a Train3D: its total length and its leading vehicle's half length. The first vehicle
## leads, the last one once the train has reversed (TrainMovement.is_reversed); `turned` asks for the
## other end, for a train that will have reversed (an odd number of times) by the time it arrives.
static func lead_distance_of(train: Train3D, turned: bool = false) -> float:
	if not is_instance_valid(train) or train.vehicles.is_empty():
		return 0.0
	var reversed: bool = train.movement != null and train.movement.is_reversed
	var leading: RailVehicle3D = train.vehicles.back() if reversed != turned else train.vehicles[0]
	return lead_distance(train.length_in_m(), RailSignalBlocks.half_length(leading))


## `centre` moved `ahead` metres in its direction of travel: the stop target for the leading vehicle of a
## train centred on `centre`. Stays on the same track: where the track ends sooner (a stop close to a
## buffer or a joint), the place is held at the track's end, so the train stands as far forward as the
## track allows rather than running onto a track the route may not take. A terminus against a buffer
## therefore stops the train with its nose at the end, which is what should happen there.
static func lead_place(centre: TrackStopPoint, ahead: float) -> TrackStopPoint:
	var length: float = centre.track.curve.get_baked_length()
	var sign: float = 1.0 if centre.direction == Enums.PathDirection.TRACK_NODES_INCREASE else -1.0
	var offset: float = clampf(centre.offset + sign * maxf(0.0, ahead), 0.0, length)
	return TrackStopPoint.of(centre.track, offset, centre.direction)


## The stop targets for `train` at `stop`, one per direction: centres() moved by its lead distance.
static func targets_for(train: Train3D, stop: RailStationData, tracks: AbstractInfrLineStore) -> Array[TrackStopPoint]:
	var ahead: float = lead_distance_of(train)
	var places: Array[TrackStopPoint] = []
	for centre: TrackStopPoint in centres(stop, tracks):
		places.append(lead_place(centre, ahead))
	return places

## Where a train can stand for a route point, once per direction of travel (node order first): a rail
## stop's centres, or a rail marker's places (RailMarkerData.places()). Empty for other kinds (road
## points), for a stop that is not a rail stop, and for a stop or marker that no longer exists.
## Like centres(), the places are where the train's middle belongs; targets_for() turns a stop's into
## its leading vehicle's targets. Markers are passed through rather than stopped at, unless the train
## reverses there (step 3), so what a train does at one is the path's business, not this function's.
static func for_point(point: RoutePoint, stops: Dictionary, tracks: AbstractInfrLineStore, markers: RailMarkerStore) -> Array[TrackStopPoint]:
	var none: Array[TrackStopPoint] = []
	if point == null:
		return none
	match point.kind:
		RoutePoint.Kind.STOP:
			var stop: RailStationData = stops.get(point.target_num) as RailStationData
			return centres(stop, tracks) if stop != null else none
		RoutePoint.Kind.RAIL_MARKER:
			var marker: RailMarkerData = markers.get_by_num(point.target_num) if markers != null else null
			return marker.places(tracks) if marker != null else none
	return none
