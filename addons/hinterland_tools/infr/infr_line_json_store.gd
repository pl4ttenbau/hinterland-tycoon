@tool
class_name InfrJsonStore extends RefCounted

const JSON_LINE_WIDTH: int = 120
## How many line numbers share one group below EditorRoads/EditorRails: 0__49, 50__99, ...
const GROUP_SIZE: int = 50

# JSON is the saved source of truth. Only unsaved cached lines are merged into it;
# removing an edit from the cache discards that edit, not the saved road.

static func path_for(world: Node, domain: StringName) -> String:
	if world.map_key.is_empty() or world.map_key.get_file() != world.map_key or world.map_key in [".", ".."]:
		return ""
	return MapPaths.json(world.map_key, EnumInfrDomain.json_stem(domain))

static func failure(message: String) -> EditorActionResult:
	return EditorActionResult.failure(message)

static func read_records(path: String) -> InfrCatalogReadResult:
	return InfrCatalogReadResult.read(path)

static func validate_records(records: Variant) -> String:
	return InfrLineValidator.validate_records(records)

static func valid_vector(value: Variant) -> bool:
	return InfrLineValidator.valid_vector(value)

static func vec_array(vector: Vector3) -> Array:
	return [vector.x, vector.y, vector.z]

static func container_for(world: WorldMapScene, domain: StringName) -> Node3D:
	return EditorCache.ensure_container(world, domain)

static func next_number(world: WorldMapScene, domain: StringName) -> int:
	var source: InfrCatalogReadResult = read_records(path_for(world, domain))
	if not source.ok:
		push_warning(source.error)
		return -1
	var number: int = 1
	for record: Dictionary in source.records:
		number = maxi(number, int(record.num) + 1)
	return number

func save_world(world: WorldMapScene, domain: StringName) -> EditorActionResult:
	var container: Node3D = container_for(world, domain)
	if container == null:
		return failure("The open world has no matching infrastructure container.")
	var lines: Array[EditorInfrLine3D] = []
	# Save every cached edit, including hidden ones. Reference geometry under
	# EditorObjects is never written back over newer JSON or external deletions.
	for node: Node in container.get_children():
		if node is EditorInfrLine3D and node.infr_domain == domain:
			lines.append(node)
	return save_lines(path_for(world, domain), lines, domain, world, "bulk")

## Diagnostics describe the actual selection, not all records retained in the catalog. In particular,
## missing reference IDs can mean either unsaved authoring or deliberate external deletion; report
## them without guessing which, and never silently merge them into a bulk save.
static func describe_save(path: String, lines: Array[EditorInfrLine3D], domain: StringName, world: Node = null, mode: String = "single") -> Dictionary:
	if world == null and not lines.is_empty():
		world = WorldUtils.owning_map(lines[0])
	var selected: Array = []
	var selected_ids: Array[int] = []
	for line: EditorInfrLine3D in lines:
		selected.append(describe_line(line))
		selected_ids.append(line.num)
	var skipped: Array = []
	if world != null:
		for node: EditorInfrLine3D in EditorInfrLine3D.get_infr(world, domain):
			if node not in lines:
				var entry: Dictionary = describe_line(node)
				var cache: Node = EditorCache.find(world)
				entry["reason"] = "unselected_cache" if cache != null and cache.is_ancestor_of(node) else "reference"
				skipped.append(entry)
	return {"mode": mode, "map": world.map_key if world != null else "<unknown>",
		"domain": String(domain), "target": ProjectSettings.globalize_path(path),
		"selected_ids": selected_ids, "selected": selected, "skipped": skipped}

static func describe_line(line: EditorInfrLine3D) -> Dictionary:
	return {"path": String(line.get_path()) if line.is_inside_tree() else String(line.name),
		"num": line.num, "points": line.curve.point_count if line.curve != null else 0,
		"owner": String(line.owner.get_path()) if line.owner != null and line.owner.is_inside_tree() else "<none>"}

static func _save_failure(report: Dictionary, stage: String, message: String) -> EditorActionResult:
	push_warning("[InfrSave] FAILED mode=%s map=%s domain=%s target=%s stage=%s: %s" %
		[report.mode, report.map, report.domain, report.target, stage, message])
	return failure(message)

func save_lines(path: String, lines: Array[EditorInfrLine3D], domain: StringName, world: Node = null, mode: String = "single") -> EditorActionResult:
	var report: Dictionary = describe_save(path, lines, domain, world, mode)
	# Only a summary: the full report names every reference line in the scene, which made this one message up to
	# 400 KB long and could slow down the editor's Output panel.
	print("[InfrSave] BEGIN mode=%s map=%s domain=%s target=%s selected_ids=%s skipped=%d" %
		[report.mode, report.map, report.domain, report.target, report.selected_ids, report.skipped.size()])
	if path.is_empty():
		return _save_failure(report, "target", "The map has no valid infrastructure JSON path.")
	var source: InfrCatalogReadResult = read_records(path)
	if not source.ok:
		return _save_failure(report, "read/validate", source.error)
	var records: Dictionary = {}
	for original: Dictionary in source.records:
		records[int(original.num)] = original.duplicate(true)
	var missing: Array[int] = []
	var missing_paths: Array[String] = []
	for entry: Dictionary in report.skipped:
		if not records.has(entry.num) and entry.num not in report.selected_ids and entry.num not in missing:
			missing.append(entry.num)
			missing_paths.append(entry.path)
	missing.sort()
	print("[InfrSave] SOURCE existing=%d missing_excluded_ids=%s" % [records.size(), missing])
	var notice: String = ""
	if not missing.is_empty():
		# The node paths the notice refers to, of the missing lines only.
		print("[InfrSave] MISSING paths=%s" % [missing_paths])
		notice = "Scene IDs %s are absent from JSON and excluded from this save. Check the [InfrSave] node paths; use Save Single or Edit In Cache for intended edits, or reload JSON for intentional deletions." % [missing]
		push_warning("[InfrSave] " + notice)
	var seen: Dictionary = {}
	for line: EditorInfrLine3D in lines:
		var merged: EditorActionResult = _merge_line_record(line, domain, records, seen)
		if not merged.ok:
			return _save_failure(report, "merge line %d (%s)" % [line.num, line.get_path() if line.is_inside_tree() else line.name], merged.error)
	var output: Array = _prepare_records_for_save(records, domain)
	# Worked out before anything is written: if the stops cannot be updated, nothing is saved.
	var stops: Dictionary = _reanchor_stops(path, source.records, records, domain)
	if stops.has("error"):
		return _save_failure(report, "stop validation", stops.error)
	var result: EditorActionResult = write_with_backup(path, output)
	if not result.ok:
		return _save_failure(report, "validate/write", result.error)
	result.count = output.size()
	result.saved_ids.assign(seen.keys())
	result.saved_ids.sort()
	if domain == EnumInfrDomain.RAIL:
		# Checked over the whole map, like the forks. Only a warning: the save itself is fine.
		var misses: Array[String] = RailForkGenerator.near_misses(output)
		if not misses.is_empty():
			var warning: String = "Track ends almost meet but do not join, so no train can cross: %s. Move one end exactly onto the other." % "; ".join(misses)
			push_warning("[InfrSave] " + warning)
			notice = (notice + " " + warning).strip_edges()
	result.notice = notice
	print("[InfrSave] WROTE target=%s saved_ids=%s saved_count=%d catalog_count=%d backup=%s" %
		[report.target, result.saved_ids, result.saved_ids.size(), result.count, result.backup])
	if stops.has("records"):
		var written: EditorActionResult = write_text_with_backup(stops.path, InfrJsonFormatter.interchanges_text(stops.records))
		if not written.ok:
			return _save_failure(report, "stop write (infrastructure already saved)", "Saved %s, but the stops on changed lines were not updated: %s" % [path.get_file(), written.error])
		print("[InfrSave] WROTE stops=%s count=%d backup=%s" % [stops.path, stops.records.size(), written.backup])
	print("[InfrSave] COMPLETE map=%s domain=%s target=%s" % [report.map, report.domain, report.target])
	return result

## Stops (interchanges.json, next to the line file) name a node by its index. When a line gains or loses
## points, later indices shift and a stop would silently jump to another node; so its stops are moved
## back to where they stood (EditorStopAnchors.reanchor_stops). Returns {} when nothing needs to change,
## {"path", "records"} with the updated catalog, or {"error"} when the catalog cannot be read.
func _reanchor_stops(path: String, old_list: Array, new_records: Dictionary, domain: StringName) -> Dictionary:
	var old_records: Dictionary = {}
	var changed: bool = false
	for record: Dictionary in old_list:
		var num: int = int(record.num)
		old_records[num] = record
		if new_records.has(num) and new_records[num].points.size() != record.points.size():
			changed = true
	var catalog_path: String = path.get_base_dir().path_join("interchanges.json")
	if not changed or not FileAccess.file_exists(catalog_path):
		return {}
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(catalog_path))
	if InterchangesLoader.validate_definitions(catalog) != OK:
		return {"error": "interchanges.json is invalid, so the stops on lines with added or removed points cannot be updated. Fix it first."}
	var report: Array[String] = EditorStopAnchors.reanchor_stops(catalog, domain, old_records, new_records)
	if report.is_empty():
		return {}
	for line: String in report:
		print("Re-anchored " + line)
	return {"path": catalog_path, "records": catalog}

func _merge_line_record(line: EditorInfrLine3D, domain: StringName, records: Dictionary, seen: Dictionary) -> EditorActionResult:
	if line.num < 0 or seen.has(line.num) or line.curve == null or line.curve.point_count < 2:
		return failure("Cannot save duplicate/negative IDs or curves with fewer than two points.")
	seen[line.num] = true
	var old_record: Dictionary = records.get(line.num, {})
	var problem: String = _validate_anchor_changes(line, old_record.get("points", []))
	if not problem.is_empty():
		return failure(problem)
	records[line.num] = line_to_record(line, domain, old_record)
	return EditorActionResult.success()

## The JSON record for `line`, exactly as a save builds it before rounding and formatting: world-space
## positions and handles, number, name, type and (roads) the smoothing flag. `old_record` is the saved
## record being replaced: its other top-level fields are kept, and so is each point's metadata (forks,
## stations, ...) when the point count is unchanged. Callers check anchors first (see _merge_line_record).
## Static and side-effect free, so tests can round-trip lines through the real save conversion.
static func line_to_record(line: EditorInfrLine3D, domain: StringName, old_record: Dictionary = {}) -> Dictionary:
	var record: Dictionary = old_record.duplicate(true)
	var old_points: Array = record.get("points", [])
	record["num"] = line.num
	record["name"] = line.infr_name
	if domain == EnumInfrDomain.RAIL and not line.rail_gauge.is_empty():
		record["type"] = line.rail_gauge
	elif not record.has("type"):
		record["type"] = EnumInfrDomain.default_type(domain)
	if domain == EnumInfrDomain.ROAD:
		record["autosmooth"] = line.autosmooth
	var points: Array = []
	for index: int in range(line.curve.point_count):
		points.append(_serialize_curve_point(line, index, old_points))
	record["points"] = points
	return record

static func _validate_anchor_changes(line: EditorInfrLine3D, old_points: Array) -> String:
	# Index-based metadata must not silently move to another anchor after edits.
	if old_points.size() != line.curve.point_count:
		for point: Dictionary in old_points:
			for key: String in point:
				if key in ["pos", "handleIn", "handleOut"]:
					continue
				if line.infr_domain == EnumInfrDomain.RAIL and _is_generated_fork(point, key):
					continue
				return "Record %d has point metadata and a changed point count; preserve its anchors before saving." % line.num
	return ""

## A rail fork that lists only its tracks is rebuilt from the geometry on every save
## (_prepare_records_for_save), so losing it with a changed point count loses nothing: the generator puts
## it back on whichever points are the ends now. A fork with anything else in it (e.g. "static") carries
## hand-made meaning and still blocks the save like any other metadata.
static func _is_generated_fork(point: Dictionary, key: String) -> bool:
	return key == "fork" and point.fork is Dictionary and point.fork.keys() == ["connectiveTracks"]

static func _serialize_curve_point(line: EditorInfrLine3D, index: int, old_points: Array) -> Dictionary:
	var point: Dictionary = old_points[index].duplicate(true) if old_points.size() == line.curve.point_count else {}
	point["pos"] = vec_array(line.to_global(line.curve.get_point_position(index)))
	# Handles are offsets, so apply only the basis, without translation.
	point["handleIn"] = vec_array(line.global_basis * line.curve.get_point_in(index))
	point["handleOut"] = vec_array(line.global_basis * line.curve.get_point_out(index))
	return point

func _prepare_records_for_save(records: Dictionary, domain: StringName) -> Array:
	# Resolve crossings against the rounded positions that JSON will contain.
	round_positions(records.values())
	if domain == EnumInfrDomain.ROAD:
		RoadEndpointConnection.update_json(records)
	elif domain == EnumInfrDomain.RAIL:
		# Rail switches likewise: every track end gets the tracks a train can continue into. This rewrites
		# the forks of the whole map, not just the edited lines, so the file always matches the geometry
		# (the same result as tools/rail/tracks.sh forks --write).
		var forks: Dictionary = RailForkGenerator.apply(records.values())
		for record: Dictionary in forks.records:
			records[int(record.num)] = record
	var ids: Array = records.keys()
	ids.sort()
	var output: Array = []
	for num: int in ids:
		var record: Dictionary = records[num]
		output.append(record)
	return output

static func round_positions(records: Array) -> void:
	InfrJsonFormatter.round_positions(records)

static func format_json(value: Variant, depth: int = 0, prefix_width: int = 0, position: bool = false) -> String:
	return InfrJsonFormatter.format_json(value, depth, prefix_width, position)

static func write_with_backup(path: String, records: Array) -> EditorActionResult:
	var problem: String = validate_records(records)
	if not problem.is_empty():
		return failure(problem)
	# Work on a copy so serialization does not modify live curves/caller data.
	records = records.duplicate(true)
	round_positions(records)
	return write_text_with_backup(path, format_json(records) + "\n")

## Safe replace with one backup. The game's stop export needs the same, so it lives in JsonFileUtils;
## this only turns its result into the editor's EditorActionResult.
static func write_text_with_backup(path: String, contents: String) -> EditorActionResult:
	var written: Dictionary = JsonFileUtils.write_text_with_backup(path, contents)
	if not written.error.is_empty():
		return failure(written.error)
	return EditorActionResult.success(0, written.backup)

static func reference_container_for(world: Node, domain: StringName) -> Node3D:
	var cache: Node = EditorCache.find(world)
	for node: Node in world.find_children("*", "", true, false):
		if cache != null and cache.is_ancestor_of(node):
			continue
		if EnumInfrDomain.is_reference_container(node, domain):
			return node as Node3D
	return null

func load_world(world: Node, domain: StringName, history: Object = null) -> EditorActionResult:
	var source: InfrCatalogReadResult = read_records(path_for(world, domain))
	if not source.ok:
		return failure(source.error)
	if not source.exists:
		return failure("No JSON file exists at " + path_for(world, domain))
	var container: Node3D = reference_container_for(world, domain)
	if container == null:
		return failure("The open world has no matching EditorObjects infrastructure container.")
	var lines: Array[EditorInfrLine3D] = []
	var inverse: Transform3D = container.global_transform.affine_inverse()
	for record: Dictionary in source.records:
		lines.append(_create_line_from_record(record, domain, inverse))
	var previous: EditorSceneSnapshot = EditorSceneSnapshot.capture(container, world, domain)
	var owner: Node = world if world is WorldEditorObjects else container.owner
	var state: EditorSceneSnapshot = EditorSceneSnapshot.for_nodes(_group_by_number(lines), owner, world, domain)
	# The groups are the roots; without an owner of their own the lines in them would not be saved.
	for line: EditorInfrLine3D in lines:
		state.owners[line] = owner
	_commit_references(container, state, previous, history)
	return EditorActionResult.success(lines.size())

## Puts the lines into plain nodes by their number, 50 in each, so that one of 600 roads is quickly found in the
## Scene dock. Returns the groups in order. Only for the reader: whatever looks for lines searches the whole
## tree. Godot allows no dots in node names, hence 0__49.
static func _group_by_number(lines: Array[EditorInfrLine3D]) -> Array[Node]:
	lines.sort_custom(func(a: EditorInfrLine3D, b: EditorInfrLine3D) -> bool: return a.num < b.num)
	var groups: Array[Node] = []
	var last_start: int = -1
	for line: EditorInfrLine3D in lines:
		@warning_ignore("integer_division")
		var start: int = line.num / GROUP_SIZE * GROUP_SIZE
		if start != last_start:
			var group := Node3D.new()
			group.name = "%d__%d" % [start, start + GROUP_SIZE - 1]
			groups.append(group)
			last_start = start
		groups[-1].add_child(line)
	return groups

func _create_line_from_record(record: Dictionary, domain: StringName, inverse: Transform3D) -> EditorInfrLine3D:
	var line: EditorInfrLine3D = EditorInfrLine3D.of(domain, int(record.num), record.get("name", "unnamed"), record.get("autosmooth", true))
	line.create_curve_from_dict(record)
	line.position = inverse * WorldUtils.vec3_from_float_arr(record.points[0].pos)
	for index: int in range(line.curve.point_count):
		line.curve.set_point_position(index, inverse * line.curve.get_point_position(index) - line.position)
		line.curve.set_point_in(index, inverse.basis * line.curve.get_point_in(index))
		line.curve.set_point_out(index, inverse.basis * line.curve.get_point_out(index))
	return line

func _commit_references(container: Node3D, state: EditorSceneSnapshot, previous: EditorSceneSnapshot, history: Object) -> void:
	if history != null:
		history.create_action("Load infrastructure JSON into EditorObjects", UndoRedo.MERGE_DISABLE, state.world)
		history.add_do_method(self, "replace_references", container, state)
		history.add_undo_method(self, "replace_references", container, previous)
		for node: Node in state.roots:
			history.add_do_reference(node)
		for node: Node in previous.roots:
			history.add_undo_reference(node)
		history.commit_action()
	else:
		replace_references(container, state)
		for node: Node in previous.roots:
			node.queue_free()

func replace_references(container: Node3D, state: EditorSceneSnapshot) -> void:
	for node: Node in container.get_children():
		container.remove_child(node)
	for node: Node in state.roots:
		container.add_child(node)
	state.restore_owners()
	EditorCache.refresh_source_visibility(state.world, state.domain)

static func domain_roots(cache: Node3D, domain: StringName) -> Array[Node]:
	var roots: Array[Node] = []
	for node: Node in cache.get_children():
		if node is EditorInfrLine3D and node.infr_domain == domain:
			roots.append(node)
	return roots

func replace_domain(cache: Node3D, state: EditorSceneSnapshot) -> void:
	for node: Node in domain_roots(cache, state.domain):
		cache.remove_child(node)
	for node: Node in state.roots:
		cache.add_child(node)
	state.restore_owners()

	EditorCache.refresh_source_visibility(cache.get_parent(), state.domain)

func flush_saved(world: WorldMapScene, domain: StringName, history: Object) -> void:
	var cache: Node3D = container_for(world, domain)
	var roots: Array[Node] = domain_roots(cache, domain)
	var previous: EditorSceneSnapshot = EditorSceneSnapshot.for_nodes(roots, world, world, domain)
	# Keep the flush undoable. A detached node remains in history until the map
	# closes, avoiding invalidating earlier creation/edit actions by freeing it.
	history.create_action("Clear saved infrastructure cache", UndoRedo.MERGE_DISABLE, world)
	history.add_do_method(self, "replace_domain", cache, EditorSceneSnapshot.for_nodes([], world, world, domain))
	history.add_undo_method(self, "replace_domain", cache, previous)
	for node: Node in roots:
		history.add_undo_reference(node)
	history.commit_action()
