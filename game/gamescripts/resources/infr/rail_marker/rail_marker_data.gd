## A rail waypoint: a named place on one track that automatic trains can be routed through (train
## routing step 2, 2026-12-06), like RoadMarkerData for buses. A route that should take one way round a
## loop, or reverse at a certain spot, names a marker as one of its points.
##
## Passable in both directions: a marker is a place, not a direction. Where a train stands there in
## either direction comes from places(). `side` only says where the sign stands beside the track, looking
## from the track's first node towards its last (like RailStationData.PlatformSide).
##
## Session data like rail signals and road markers: placed during play, kept in RailsLoader.markers.
class_name RailMarkerData extends Resource

enum SignSide { RIGHT, LEFT }

@export var num: int
@export var marker_name: String
@export var track_num: int
## Metres along the track's curve from its first node. Independent of how many shape nodes the track
## has; like a signal, a marker blocks edits of its track (RailsLoader._track_has_dependencies()).
@export var offset: float
@export var side: SignSide = SignSide.RIGHT


static func of(marker_num: int, name: String, on_track: int, at_offset: float, sign_side: SignSide = SignSide.RIGHT) -> RailMarkerData:
	var marker := RailMarkerData.new()
	marker.num = marker_num
	marker.marker_name = name
	marker.track_num = on_track
	marker.offset = at_offset
	marker.side = sign_side
	return marker


## The marker's place, once per direction of travel (node order first). Empty when its track is not in
## `tracks` or the offset is not on the track.
func places(tracks: AbstractInfrLineStore) -> Array[TrackStopPoint]:
	var result: Array[TrackStopPoint] = []
	var track: RailTrackData = tracks.find(self.track_num) as RailTrackData if tracks != null else null
	if track == null:
		return result
	if track.curve == null:
		track.build_curve()
	if self.offset < 0.0 or self.offset > track.curve.get_baked_length():
		return result
	for travel: Enums.PathDirection in [Enums.PathDirection.TRACK_NODES_INCREASE, Enums.PathDirection.TRACK_NODES_DECREASE]:
		result.append(TrackStopPoint.of(track, self.offset, travel))
	return result


## The name the GUI shows: the marker's own name, or "Marker 3" when it has none.
func display_name() -> String:
	return self.marker_name if not self.marker_name.strip_edges().is_empty() else "Marker %d" % self.num
