@tool
## Shows the map's tram tracks (tram_tracks.json) in the editor: one path per track, along its road. The material draws it
## as two thin lines, one on the middle of each track, like TramTrack3D in the game (editor_tram_lines.gdshader), so they
## stay visible next to the road's own line instead of hiding under it.
##
## Preview only, like the stop labels: plain LinePath3D nodes in EditorTrams, next to EditorRoads and EditorRails below
## EditorInfr. They are not EditorInfrLine3D, so the road and rail tools never edit or save them. The game drops them and
## draws the real rails. Bad JSON leaves an earlier preview as it was.
class_name EditorTramTracksStore extends RefCounted

## Distance of each track's middle from the road's, as in the straight tile. The material draws the lines there.
const TRACK_OFFSET: float = 1.2
## Raised a little above the road line, so both stay visible.
const LIFT: float = 0.3

#region Authoring tram_tracks.json
## Lay a tram track on a saved road: a new record with the next free number in the map's tram_tracks.json
## (created if missing, backed up otherwise). Fails if the road is not in roads.json or already has one.
static func add_on_road(map_key: String, road_num: int, track_name: String = "") -> EditorActionResult:
	var tracks: Dictionary = read_tracks(map_key)
	if not tracks.error.is_empty():
		return EditorActionResult.failure(tracks.error)
	var roads: InfrCatalogReadResult = InfrJsonStore.read_records(MapPaths.json(map_key, EnumInfrDomain.json_stem(EnumInfrDomain.ROAD)))
	if not roads.ok:
		return EditorActionResult.failure(roads.error)
	if not roads.records.any(func(record: Dictionary) -> bool: return int(record.num) == road_num):
		return EditorActionResult.failure("Road %d is not saved in roads.json yet. Save the road first." % road_num)
	var next_num: int = 1
	for track: TramTrackData in tracks.tracks:
		if track.road_num == road_num:
			return EditorActionResult.failure("Road %d already has tram track %d." % [road_num, track.num])
		next_num = maxi(next_num, track.num + 1)
	var added := TramTrackData.of(next_num, road_num)
	added.line_name = track_name
	tracks.tracks.append(added)
	return _write_tracks(map_key, tracks.tracks, next_num)

## Remove the tram track lying on a road from the map's tram_tracks.json (backed up first).
static func remove_from_road(map_key: String, road_num: int) -> EditorActionResult:
	var tracks: Dictionary = read_tracks(map_key)
	if not tracks.error.is_empty():
		return EditorActionResult.failure(tracks.error)
	var kept: Array[TramTrackData] = []
	var removed: int = -1
	for track: TramTrackData in tracks.tracks:
		if track.road_num == road_num:
			removed = track.num
		else:
			kept.append(track)
	if removed < 0:
		return EditorActionResult.failure("Road %d has no tram track." % road_num)
	return _write_tracks(map_key, kept, removed)

## The map's tram tracks as unlaid TramTrackData: {"tracks": Array[TramTrackData], "error": String}.
## A missing tram_tracks.json is an empty list; an invalid one is an error, so it is never overwritten.
static func read_tracks(map_key: String) -> Dictionary:
	var tracks: Array[TramTrackData] = []
	var path: String = MapPaths.json(map_key, EnumInfrDomain.json_stem(EnumInfrDomain.TRAM))
	if not FileAccess.file_exists(path):
		return {"tracks": tracks, "error": ""}
	var records: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not records is Array:
		return {"tracks": tracks, "error": "tram_tracks.json must contain an array of tram tracks."}
	for record: Variant in records:
		var problem: String = TramMapper.validation_error(record)
		if not problem.is_empty():
			return {"tracks": tracks, "error": "tram_tracks.json: " + problem}
		tracks.append(TramMapper.tram_track_from_dict(record))
	return {"tracks": tracks, "error": ""}

## One record per line, in number order, keys in TramMapper's order.
static func format_tracks(tracks: Array[TramTrackData]) -> String:
	var sorted: Array[TramTrackData] = tracks.duplicate()
	sorted.sort_custom(func(a: TramTrackData, b: TramTrackData) -> bool: return a.num < b.num)
	var lines: PackedStringArray = []
	for track: TramTrackData in sorted:
		var record: Dictionary = TramMapper.tram_track_to_dict(track)
		var fields: PackedStringArray = []
		for key: String in record:
			fields.append("%s: %s" % [JSON.stringify(key), JSON.stringify(record[key])])
		lines.append("\t{" + ", ".join(fields) + "}")
	return "[\n" + ",\n".join(lines) + "\n]\n" if not lines.is_empty() else "[]\n"

static func _write_tracks(map_key: String, tracks: Array[TramTrackData], changed_num: int) -> EditorActionResult:
	var path: String = MapPaths.json(map_key, EnumInfrDomain.json_stem(EnumInfrDomain.TRAM))
	var written: EditorActionResult = InfrJsonStore.write_text_with_backup(path, format_tracks(tracks))
	return EditorActionResult.success(changed_num, written.backup) if written.ok else written
#endregion

#region Preview
func load_world(world: WorldEditorObjects, history: Object = null) -> EditorActionResult:
	if world.map_key.is_empty() or world.map_key.get_file() != world.map_key or world.map_key in [".", ".."]:
		return EditorActionResult.failure("The EditorObjects scene needs a valid map_key.")
	var container: EditorTrams = EditorTrams.ensure(world)
	if container == null:
		return EditorActionResult.failure("The EditorObjects scene has no EditorInfr node.")
	var tram_path: String = MapPaths.json(world.map_key, EnumInfrDomain.json_stem(EnumInfrDomain.TRAM))
	if not FileAccess.file_exists(tram_path):
		return EditorActionResult.failure("This map has no tram_tracks.json yet.")
	var trams: Variant = JSON.parse_string(FileAccess.get_file_as_string(tram_path))
	if not trams is Array:
		return EditorActionResult.failure("tram_tracks.json must contain an array of tram tracks.")
	var roads: InfrCatalogReadResult = InfrJsonStore.read_records(InfrJsonStore.path_for(world, EnumInfrDomain.ROAD))
	if not roads.ok:
		return EditorActionResult.failure(roads.error)
	var road_records: Dictionary = {}
	for record: Dictionary in roads.records:
		road_records[int(record.num)] = record
	# Resolve everything before touching the existing preview.
	var tracks: Array[Node] = []
	var inverse: Transform3D = container.global_transform.affine_inverse()
	for record: Variant in trams:
		var problem: String = TramMapper.validation_error(record)
		if problem.is_empty() and not road_records.has(int(record.roadNum)):
			problem = "Tram track %d lies on missing road %d" % [int(record.num), int(record.roadNum)]
		if not problem.is_empty():
			for built: Node in tracks:
				built.free()
			return EditorActionResult.failure(problem)
		tracks.append(_create_track(record, road_records[int(record.roadNum)], inverse))
	_commit(container, tracks, world, history)
	return EditorActionResult.success(tracks.size())

## One path per track, named like the runtime node (TramTrack_7).
func _create_track(record: Dictionary, road_record: Dictionary, inverse: Transform3D) -> LinePath3D:
	# The game's own road curve (handles, smoothing), so the preview matches the rails in the game.
	var road: RoadData = RoadMapper.road_from_data_json(road_record)
	road.build_curve()
	var line := LinePath3D.new()
	line.name = EnumInfrDomain.node_name(EnumInfrDomain.TRAM, int(record.num))
	line.set_meta("tram_track_num", int(record.num))
	line.set_meta("road_num", int(record.roadNum))
	line.curve = EditorTramTracksStore.track_curve(road.curve, inverse)
	line.material = EnumInfrDomain.line_material(EnumInfrDomain.TRAM)
	return line

## The road's `curve`, raised by LIFT and moved into the preview's local space by `inverse`.
static func track_curve(curve: Curve3D, inverse: Transform3D) -> Curve3D:
	var raised := Curve3D.new()
	for index: int in curve.point_count:
		# Handles are offsets, so only turned and scaled, not moved.
		raised.add_point(inverse * (curve.get_point_position(index) + Vector3.UP * LIFT),
			inverse.basis * curve.get_point_in(index), inverse.basis * curve.get_point_out(index))
	return raised

func _commit(container: Node3D, tracks: Array[Node], world: WorldEditorObjects, history: Object) -> void:
	var previous: EditorSceneSnapshot = EditorSceneSnapshot.capture(container)
	var state: EditorSceneSnapshot = EditorSceneSnapshot.for_nodes(tracks, world)
	if history != null:
		history.create_action("Load tram tracks JSON into EditorObjects", UndoRedo.MERGE_DISABLE, world)
		history.add_do_method(self, "replace_tracks", container, state)
		history.add_undo_method(self, "replace_tracks", container, previous)
		for track: Node in tracks:
			history.add_do_reference(track)
		for track: Node in previous.roots:
			history.add_undo_reference(track)
		history.commit_action()
	else:
		self.replace_tracks(container, state)
		for track: Node in previous.roots:
			track.queue_free()

func replace_tracks(container: Node3D, state: EditorSceneSnapshot) -> void:
	for child: Node in container.get_children():
		container.remove_child(child)
	for track: Node in state.roots:
		container.add_child(track)
	state.restore_owners()
#endregion
