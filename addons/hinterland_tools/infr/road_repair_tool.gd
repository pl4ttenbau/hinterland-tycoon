## The command behind tools/roads/roads.sh repair. Only prints a plan unless --write is given; RoadRepair says
## what is repaired and why.
##
## With --write it replaces world/<map>/jsondata/roads.json, and interchanges.json if stops had to move to
## another road, each with a .bak- copy next to it. Writing goes through InfrJsonStore, like saving in the
## editor. Exit code 0 on success (including "nothing to change"), 1 on any error, 2 on bad arguments.
extends RefCounted

const USAGE: String = "Usage: tools/roads/roads.sh repair --map <map_key> [--write]"


func run(args: PackedStringArray) -> int:
	var write: bool = false
	var map_key: String = ""
	var i: int = 0
	# Anything unknown is refused: a mistyped --write must not quietly turn a write into a plan.
	while i < args.size():
		match args[i]:
			"--write":
				write = true
			"--map":
				i += 1
				map_key = args[i] if i < args.size() else ""
			_:
				printerr("Unknown argument: %s\n%s" % [args[i], USAGE])
				return 2
		i += 1
	# A bare folder name, never a path. Also catches a missing value.
	if map_key.is_empty() or map_key.begins_with("--") or map_key.get_file() != map_key or map_key in [".", ".."]:
		printerr("Missing or invalid --map.\n" + USAGE)
		return 2
	GameTypes.ensure_initialized()
	var path: String = MapPaths.json(map_key, "roads")
	var source: InfrCatalogReadResult = InfrJsonStore.read_records(path)
	if not source.ok or not source.exists:
		printerr("Cannot read %s: %s" % [path, source.error if not source.ok else "file does not exist"])
		return 1
	var pinned: Dictionary = {}
	var problem: String = _collect_pinned(map_key, pinned)
	# Everything is read and checked before anything is written.
	var stops_path: String = MapPaths.json(map_key, "interchanges")
	var stops: Variant = []
	if problem.is_empty() and FileAccess.file_exists(stops_path):
		stops = JSON.parse_string(FileAccess.get_file_as_string(stops_path))
		if InterchangesLoader.validate_definitions(stops) != OK:
			problem = "%s is invalid, so its stops can't follow the roads. Fix it first." % stops_path
	if not problem.is_empty():
		printerr(problem)
		return 1
	var result: Dictionary = RoadRepair.repair(source.records, pinned)
	var moved_stops: Array[String] = RoadRepair.move_stops(stops, source.records, result)
	print("Road repair for %s (%s)" % [map_key, "WRITING" if write else "plan only, nothing written"])
	for line: String in moved_stops + result.report:
		print("  " + line)
	if not result.changed:
		print("Nothing to change.")
		return 0
	if not write:
		print("Run again with --write to apply. The originals are kept as .bak- copies.")
		return 0
	var saved: EditorActionResult = InfrJsonStore.write_with_backup(path, result.records)
	if not saved.ok:
		printerr("Not written: " + saved.error)
		return 1
	print("Written %s (backup: %s)." % [path, saved.backup])
	if not moved_stops.is_empty():
		var written: EditorActionResult = InfrJsonStore.write_text_with_backup(stops_path, InfrJsonFormatter.interchanges_text(stops))
		if not written.ok:
			printerr("The roads are written, but the stops are not: %s. Put the roads' backup back before you go on." % written.error)
			return 1
		print("Written %s (backup: %s)." % [stops_path, written.backup])
	print("If the map is open in Godot: load its roads from JSON again before you save any.")
	return 0


## Roads that a tram track or depot names by number: {number: what it is, in words}. Returns an error, or "".
static func _collect_pinned(map_key: String, pinned: Dictionary) -> String:
	for stem: String in ["tram_tracks", "vehicles_depots"]:
		var path: String = MapPaths.json(map_key, stem)
		if not FileAccess.file_exists(path):
			continue
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		var entries: Variant = data.get("roadDepots", []) if data is Dictionary else data
		if not entries is Array:
			return "Cannot read %s." % path
		for entry: Dictionary in entries:
			pinned[int(entry.get("roadNum", -1))] = "a tram track" if stem == "tram_tracks" else "a depot"
	return ""
