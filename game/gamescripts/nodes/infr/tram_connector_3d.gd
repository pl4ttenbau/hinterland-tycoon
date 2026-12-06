@icon("res://assets/icons/nodes_3d/icon_road.svg")
## View of one of the tram network's own tracks at a fork or corner: a through piece, a turn (see
## TramTrackNetwork.fork_tracks) or a corner track (TramTrackNetwork.corner_tracks). The single-track tile (one 1000 mm track, rails only) repeated along
## the track's curve, which trams drive on exactly, so what is drawn at a fork is what is driven.
##
## Unlike TramTrack3D this has no tram track data of its own: the network makes these tracks when it is
## built, so the view just follows the RailTrackData. Its curve is in world coordinates and already on
## the road surface, so the view stays at the origin.
class_name TramConnector3D extends Node3D

const SCENE_PATH := "res://assets/meshes/infr/tram/path_tram_single_1000mm.tscn"

## The network track shown.
var track: RailTrackData

static func of(connector: RailTrackData) -> TramConnector3D:
	var view: TramConnector3D = load(SCENE_PATH).instantiate()
	view.track = connector
	view.name = "TramConnector_%d" % connector.num
	var shown: Curve3D = connector.curve.duplicate()
	view.get_path_3d().curve = shown
	# Short pieces get one shortened tile instead of a cut-off one.
	InfrUtils.fit_short_path_mesh(view.get_track_mesh(), shown)
	return view

func get_path_3d() -> Path3D:
	return $TramPath

func get_track_mesh() -> PathMesh3D:
	return $PathMesh3D
