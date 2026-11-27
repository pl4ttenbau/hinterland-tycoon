@icon("res://assets/icons/icon_road_white.png")
## Loads the map's tram tracks (world/<map>/jsondata/tram_tracks.json) and lays each on its host road.
## Runs after the roads are loaded. A map without tram_tracks.json simply has no tram track.
class_name TramTracksLoader extends Node

@export var storage: TramTrackStore = TramTrackStore.new()
var is_loaded: bool = false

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
	self.is_loaded = true
	return OK
#endregion

#region Spawning
## Track ends closer than this to a node of another tram track continue there (a joint or junction)
## instead of getting a U-turn endcap. Roads meet at shared nodes, so their tram tracks do too.
const JOIN_DISTANCE: float = 1.5

## One view per loaded track; runs once the roads are spawned, so the track sits on a finished road.
func spawn_tram_tracks() -> void:
	for track: TramTrackData in self.storage.get_all():
		if self.storage.find_container(track.num) != null:
			continue
		var caps: Array[bool] = TramTracksLoader.capped_ends(track, self.storage.get_all())
		var view: TramTrack3D = TramTrack3D.of(track, caps[0], caps[1])
		self.add_child(view)
		self.storage.add_container(view)

## [start capped, end capped]: an end is capped unless another track has a node within JOIN_DISTANCE.
static func capped_ends(track: TramTrackData, tracks: Array[TramTrackData]) -> Array[bool]:
	var caps: Array[bool] = []
	for end: AbstractInfrNode in [track.first_node(), track.last_node()]:
		var joined: bool = false
		for other: TramTrackData in tracks:
			if other == track or not other.is_near(end.position, JOIN_DISTANCE):
				continue
			for node: AbstractInfrNode in other.nodes:
				if node.position.distance_to(end.position) <= JOIN_DISTANCE:
					joined = true
					break
			if joined:
				break
		caps.append(not joined)
	return caps

func _on_roads_spawned() -> void:
	if self.is_loaded:
		self.spawn_tram_tracks()
#endregion
