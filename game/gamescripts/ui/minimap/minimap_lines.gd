## Roads, railway and tram tracks on the minimap, each a MinimapLineLayer. Looks once a second whether something was built
## or removed. This node stands in the middle of the map.
class_name MinimapLines extends Node2D

const REFRESH_SECONDS: float = 1.0

var _since_refresh: float = REFRESH_SECONDS

## The dark edges of the roads: the same mesh as the roads, a little wider and below all of them, so that no edge runs
## across a junction.
@onready var _road_edges: MinimapLineLayer = $RoadEdges
@onready var _roads: MinimapLineLayer = $Roads
@onready var _tracks: MinimapLineLayer = $Tracks
@onready var _tram_tracks: MinimapLineLayer = $TramTracks


func _process(delta: float) -> void:
	_since_refresh += delta
	if _since_refresh < REFRESH_SECONDS or not is_visible_in_tree():
		return
	_since_refresh = 0.0
	if is_instance_valid(Managers.roads):
		take_roads(Managers.roads.storage.get_all())
	if is_instance_valid(Managers.rails):
		_tracks.take(Managers.rails.track_storage.get_all())
	if is_instance_valid(Managers.tram_tracks):
		_tram_tracks.take(Managers.tram_tracks.storage.get_all())


func take_roads(roads: Array[RoadData]) -> void:
	if _roads.take(roads):
		_road_edges.mesh = _roads.mesh


func show_view(view: MinimapView) -> void:
	for layer: MinimapLineLayer in [_road_edges, _roads, _tracks, _tram_tracks]:
		layer.show_view(view)
