@icon("res://assets/icons/icon_road_white.png")
## Loads the map's tram tracks (world/<map>/jsondata/trams.json) and lays each on its host road.
## Runs after the roads are loaded. A map without trams.json simply has no tram track.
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
