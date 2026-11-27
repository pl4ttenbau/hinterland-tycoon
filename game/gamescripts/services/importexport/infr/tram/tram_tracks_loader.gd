@icon("res://assets/icons/icon_road_white.png")
## Loads the map's tram tracks (world/<map>/jsondata/tram_tracks.json) and lays each on its host road.
## Runs after the roads are loaded. A map without tram_tracks.json simply has no tram track.
class_name TramTracksLoader extends Node

@export var storage: TramTrackStore = TramTrackStore.new()
## The running tracks trams drive on, built from the loaded tram tracks (see TramTrackNetwork).
var network: TramTrackNetwork
var is_loaded: bool = false

## The network's junctions and nodes reference each other; break the cycles when the loader goes away.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and self.network != null:
		self.network.release()
		self.network = null

#region Loading
## Every record is checked (format, unique number, existing road) before any track is stored, so a
## bad file leaves no partial tram network.
func load_tram_tracks(roads: RoadStore, map_key: String = GlobalState.selected_map_name) -> Error:
	if self.is_loaded:
		return OK
	if roads == null:
		return ERR_UNCONFIGURED
	var path: String = MapPaths.json(map_key, EnumInfrDomain.json_stem(EnumInfrDomain.TRAM))
	if not FileAccess.file_exists(path):
		# No tram track: an empty network, so callers never need to check for null.
		self.network = TramTrackNetwork.new()
		self.is_loaded = true
		return OK
	var records: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not records is Array:
		push_error("%s must contain an array of tram tracks" % path)
		return ERR_PARSE_ERROR
	var tracks: Array[TramTrackData] = []
	var seen: Dictionary = {}
	for record: Variant in records:
		var track: TramTrackData = TramMapper.tram_track_from_dict(record) if record is Dictionary else null
		if track == null:
			if not record is Dictionary:
				push_error("Tram track records must be objects")
			return ERR_INVALID_DATA
		if seen.has(track.num):
			push_error("Two tram tracks use num %d" % track.num)
			return ERR_INVALID_DATA
		if roads.find(track.road_num) == null:
			push_error("Tram track %d lies on missing road %d" % [track.num, track.road_num])
			return ERR_INVALID_DATA
		seen[track.num] = true
		tracks.append(track)
	for track: TramTrackData in tracks:
		track.follow(roads.find(track.road_num))
		self.storage.add(track)
	self.network = TramTrackNetwork.build(self.storage.get_all())
	self.is_loaded = true
	return OK
#endregion

#region Spawning
## One view per loaded track; runs once the roads are spawned, so the track sits on a finished road.
## The network decides which ends are line ends, so the endcaps and the U-turn tracks always agree.
func spawn_tram_tracks() -> void:
	for track: TramTrackData in self.storage.get_all():
		if self.storage.find_container(track.num) != null:
			continue
		var view: TramTrack3D = TramTrack3D.of(track,
			self.network.end_trim(track.num, false), self.network.end_trim(track.num, true),
			TramTracksLoader.shows_endcap(self.network, track.num, false), TramTracksLoader.shows_endcap(self.network, track.num, true))
		self.add_child(view)
		self.storage.add_container(view)
	self.spawn_connectors()
	self.spawn_switches()

## The single-track rails along every through piece and turn at T forks and every corner track
## (TramConnector3D), in the room the road tiles leave free there. Spawned once: a track that already
## has its view is skipped.
func spawn_connectors() -> void:
	var connectors: Array[RailTrackData] = self.network.fork_tracks.duplicate()
	connectors.append_array(self.network.corner_tracks)
	for connector: RailTrackData in connectors:
		if self.has_node("TramConnector_%d" % connector.num):
			continue
		self.add_child(TramConnector3D.of(connector))

## Whether one end of a tram track shows the U-turn endcap mesh: at a line end, unless a depot
## stands there. The U-turn track is built either way, so trams still turn round, hidden inside the
## depot building (TramDepot3D.align_to_track() places it over the U-turn).
static func shows_endcap(tram_network: TramTrackNetwork, tram_track_num: int, at_last: bool) -> bool:
	return tram_network.is_capped(tram_track_num, at_last) and TramDepotData.at_end(tram_track_num, at_last) == null

## A clickable switch post (RailJunction3D, the same view rail switches use) at every facing switch
## of the network, where a tram really chooses its way; clicking it flips the switch. Spawned once:
## a switch that already has its view is skipped.
func spawn_switches() -> void:
	for junction: RailJunctionData in self.network.facing_switches:
		if is_instance_valid(junction.fork3d):
			continue
		var view: RailJunction3D = RailJunction3D.of(junction)
		self.add_child(view)
		# The network set the switch up before this view existed, so show its setting now.
		view.refresh_switch_view()
		view.adjust_rotation()

func _on_roads_spawned() -> void:
	if self.is_loaded:
		self.spawn_tram_tracks()
#endregion
