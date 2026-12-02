## Measures every road crossing on a map and flags the ones that look wrong, as the groundwork for the
## junction generator (gameplay fixes step 5). Report only: it changes nothing.
##
##   tools/roads/junctions.sh --map harzmountains                        all crossings
##   tools/roads/junctions.sh --map harzmountains --flagged              only crossings with a flag
##   tools/roads/junctions.sh --map harzmountains --near 3170,1187       crossings within 50 m of x,z
##   tools/roads/junctions.sh --map harzmountains --near 3170,1187 --radius 120
##
## Why: today a crossing is one patch (RoadCrossing3D), a fan of triangles over the convex hull of the
## road ends, with one region of the road texture squeezed over all of it. Which crossings suffer from
## that, and how badly, is hard to see by flying around. Per crossing the report gives:
## - where it is, and which roads meet there (end or passing through, with their type);
## - arms: how many road directions leave it, and the smallest angle between two neighbouring arms;
## - step: how far apart in height the roads' nodes are at the crossing. The patch has one centre
##   height, so roads arriving at different heights leave edges and gaps;
## - tilt: the height difference across the patch outline (a crossing on a slope);
## - size: the patch's larger side in plan view, and stretch: how much larger the texture appears on
##   the patch than on the widest road (1.0 = same scale, see stretch());
## - capped: road ends whose trim hit RoadCrossing.MAX_TRIM or MAX_ROAD_SHARE, so they still overlap
##   another road.
## Flags (see FLAG_* thresholds) mark what the generator must handle; flagged crossings come first.
##
## Joints of just two roads are listed too, but only flagged ones: "seam" where RoadJoints could neither
## give both ends one direction nor round the corner (the square-cut ends then leave a wedge gap on
## the outside of the bend), and "step" as above. See measure_joint().
##
## Runs headless through road_junction_report_cli.gd: the roads come from world/<map>/jsondata/
## roads.json and are aligned (RoadJoints.align()) exactly as the game does at load, so the trims and
## outlines are the ones you see in game. Exit code 0 on success, 1 on a read error, 2 on bad arguments.
class_name RoadJunctionReport extends RefCounted

const USAGE: String = "Usage: tools/roads/junctions.sh --map <map_key> [--flagged] [--near x,z [--radius metres]]"
const DEFAULT_RADIUS: float = 50.0

## Roads arriving more than this far apart in height (metres) leave a visible step at the patch edge.
const FLAG_STEP: float = 0.05
## A patch outline rising more than this (metres) is on a slope; one flat fan bends badly there.
const FLAG_TILT: float = 0.3
## Texture appearing more than this many times larger than on the road looks smeared.
const FLAG_STRETCH: float = 2.5
## Neighbouring arms closer than this (degrees) make long, thin overlaps.
const FLAG_ACUTE: float = 35.0
## A joint left with a seam shows a gap from this bend on (degrees).
const FLAG_SEAM_BEND: float = 3.0

## Share of the drivable width that the patch's texture region covers on the road itself: the asphalt
## region is taken from the middle 80 % of the width (RoadCrossing3D.asphalt_region()), then inset on
## both sides by REGION_INSET.
const ASPHALT_SHARE: float = 0.8 * (1.0 - 2.0 * RoadCrossing3D.REGION_INSET)

## Runs the report for the user arguments after "--"; returns the process exit code.
func run(args: PackedStringArray) -> int:
	var map_key: String = ""
	var flagged_only: bool = false
	var near: Variant = null
	var radius: float = DEFAULT_RADIUS
	var i: int = 0
	# Anything unknown is refused rather than ignored, like tracks.sh.
	while i < args.size():
		match args[i]:
			"--map":
				i += 1
				map_key = args[i] if i < args.size() else ""
			"--flagged":
				flagged_only = true
			"--near":
				i += 1
				near = _parse_point(args[i] if i < args.size() else "")
				if near == null:
					printerr("--near needs x,z, e.g. --near 3170,1187\n" + USAGE)
					return 2
			"--radius":
				i += 1
				var value: String = args[i] if i < args.size() else ""
				if not value.is_valid_float() or float(value) <= 0.0:
					printerr("--radius needs a positive number of metres\n" + USAGE)
					return 2
				radius = float(value)
			_:
				printerr("Unknown argument: %s\n%s" % [args[i], USAGE])
				return 2
		i += 1
	# Same rule as tracks.sh: a bare folder name, never a path.
	if map_key.is_empty() or map_key.begins_with("--") or map_key.get_file() != map_key or map_key in [".", ".."]:
		printerr("Missing or invalid --map.\n" + USAGE)
		return 2
	GameTypes.ensure_initialized()
	var roads: Array[RoadData] = load_roads(map_key)
	if roads.is_empty():
		printerr("No roads in %s." % MapPaths.json(map_key, "roads"))
		return 1
	RoadJoints.align(roads)
	var rows: Array[Dictionary] = []
	for crossing: RoadCrossing in RoadJoints.crossings(roads):
		var row: Dictionary = measure(crossing)
		if near != null and Vector2(row.position.x, row.position.z).distance_to(near) > radius:
			continue
		if flagged_only and (row.flags as Array).is_empty():
			continue
		rows.append(row)
	# Joints of two roads only when something is wrong there: a map has hundreds of fine ones.
	for meeting: RoadMeeting in RoadMeeting.find_all(roads):
		if meeting.kind() != RoadMeeting.Kind.JOINT:
			continue
		var joint: Dictionary = measure_joint(meeting)
		if (joint.flags as Array).is_empty():
			continue
		if near != null and Vector2(joint.position.x, joint.position.z).distance_to(near) > radius:
			continue
		rows.append(joint)
	sort_rows(rows)
	print("Road junctions of %s: %d roads%s" % [map_key, roads.size(),
		"" if near == null else ", within %.0f m of %.0f,%.0f" % [radius, near.x, near.y]])
	for row: Dictionary in rows:
		print(format(row))
	print(summary(rows))
	return 0

## The roads of `map_key` as the game loads them, unaligned. Empty when the file is missing or broken.
static func load_roads(map_key: String) -> Array[RoadData]:
	var roads: Array[RoadData] = []
	var text: String = FileAccess.get_file_as_string(MapPaths.json(map_key, "roads"))
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not parsed is Array:
		return roads
	for record: Variant in parsed:
		if record is Dictionary:
			roads.append(RoadMapper.road_from_data_json(record))
	return roads

#region Measuring
## Everything the report knows about one crossing (call after RoadJoints.align()):
## {position: Vector3, members: Array[String], arms: int, min_angle: float (degrees), step: float,
##  tilt: float, size: float, stretch: float, capped: Array[String], flags: Array[String]}.
static func measure(crossing: RoadCrossing) -> Dictionary:
	var meeting: RoadMeeting = crossing.meeting
	var members: Array[String] = []
	var directions: Array[Vector2] = []
	var heights: Array[float] = []
	var capped: Array[String] = []
	for end: RoadEnd in meeting.ends:
		members.append("%d %s end" % [end.road.num, type_label(end.road)])
		directions.append(Vector2(end.away().x, end.away().z))
		heights.append(end.position().y)
		if is_capped(end):
			capped.append(str(end.road.num))
	for node: RoadNode in meeting.through:
		var road: RoadData = node.parent_line as RoadData
		members.append("%d %s through" % [road.num, type_label(road)])
		var along: Vector3 = RoadCrossing.passing_direction(node)
		directions.append(Vector2(along.x, along.z))
		directions.append(Vector2(-along.x, -along.z))
		heights.append(node.position.y)
	var outline: Array[Vector3] = crossing.outline()
	var bounds := AABB(outline[0], Vector3.ZERO) if not outline.is_empty() else AABB()
	for point: Vector3 in outline:
		bounds = bounds.expand(point)
	var size: float = maxf(bounds.size.x, bounds.size.z)
	var row: Dictionary = {
		"position": meeting.position,
		"members": members,
		"arms": directions.size(),
		"min_angle": min_angle(directions),
		"step": heights.max() - heights.min() if not heights.is_empty() else 0.0,
		"tilt": bounds.size.y,
		"size": size,
		"stretch": stretch(size, crossing.widest_road()),
		"capped": capped,
	}
	row.flags = flags(row)
	return row

## A joint of two road ends: {kind: "joint", position, members, bend (degrees), outcome ("aligned",
## "rounded" or "seam"), step, flags}. Call after RoadJoints.align(), whose result it reads back: a
## rounded corner has both ends trimmed, an aligned joint has both end headings set.
## The bend is measured after alignment: true for a seam (nothing changed there), smaller for an
## aligned joint, whose ends already turn towards each other.
static func measure_joint(meeting: RoadMeeting) -> Dictionary:
	var members: Array[String] = []
	var heights: Array[float] = []
	var trimmed: int = 0
	var headed: int = 0
	for end: RoadEnd in meeting.ends:
		members.append("%d %s %s" % [end.road.num, type_label(end.road), "end" if end.at_last else "start"])
		heights.append(end.position().y)
		trimmed += 1 if end.road.corner_trim(end.at_last) > 0.0 else 0
		var heading: Vector3 = end.road.end_heading if end.at_last else end.road.start_heading
		headed += 0 if heading.is_zero_approx() else 1
	var outcome: String = "rounded" if trimmed == 2 else "aligned" if headed == 2 else "seam"
	var bend: float = rad_to_deg(meeting.bend())
	var row: Dictionary = {
		"kind": "joint", "position": meeting.position, "members": members, "bend": bend,
		"outcome": outcome, "step": heights.max() - heights.min(),
	}
	var found: Array[String] = []
	if float(row.step) > FLAG_STEP:
		found.append("step")
	# A seam at an almost straight joint is too narrow to see.
	if outcome == "seam" and bend > FLAG_SEAM_BEND:
		found.append("seam")
	row.flags = found
	return row

## The road type the game draws `road` with. Roads saved without a type (most of the older Harz roads)
## get the default one; their key reads "<null>", so name the default instead.
static func type_label(road: RoadData) -> String:
	var definition: RoadType = road.get_road_type()
	var known: bool = GameTypes.road_types.has(road.infr_type_key)
	if definition == null:
		return "%s (unknown)" % road.infr_type_key
	return definition.key if known else "%s (default)" % definition.key

## The smallest angle between two neighbouring `directions` (plan view), in degrees; 360 for fewer
## than two.
static func min_angle(directions: Array[Vector2]) -> float:
	if directions.size() < 2:
		return 360.0
	var angles: Array[float] = []
	for direction: Vector2 in directions:
		angles.append(fposmod(direction.angle(), TAU))
	angles.sort()
	var smallest: float = TAU - angles[-1] + angles[0]
	for index: int in range(1, angles.size()):
		smallest = minf(smallest, angles[index] - angles[index - 1])
	return rad_to_deg(smallest)

## How many times larger the texture appears on a patch of `size` metres than on `road`. The patch maps
## its larger side onto the asphalt region, which on the road covers ASPHALT_SHARE of the drivable
## width; so a patch exactly that wide shows the texture at the road's own scale (1.0).
static func stretch(size: float, road: RoadData) -> float:
	var on_road: float = 2.0 * RoadJoints.half_width(road) * ASPHALT_SHARE
	return size / on_road if on_road > 0.0 else 0.0

## Whether the end's trim reached its limit (RoadCrossing.end_trim()), so it may still overlap.
static func is_capped(end: RoadEnd) -> bool:
	var limit: float = minf(RoadCrossing.MAX_TRIM, end.road.length() * RoadCrossing.MAX_ROAD_SHARE)
	return end.road.corner_trim(end.at_last) >= limit - 0.001

## The flag words for a measured row, in a fixed order.
static func flags(row: Dictionary) -> Array[String]:
	var found: Array[String] = []
	if float(row.step) > FLAG_STEP:
		found.append("step")
	if float(row.tilt) > FLAG_TILT:
		found.append("slope")
	if float(row.stretch) > FLAG_STRETCH:
		found.append("stretched")
	if float(row.min_angle) < FLAG_ACUTE:
		found.append("acute")
	if not (row.capped as Array).is_empty():
		found.append("overlap")
	return found
#endregion

#region Output
## Flagged crossings first (most flags first), then by position, so a rerun lines up with the last one.
static func sort_rows(rows: Array[Dictionary]) -> void:
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var flags_a: int = (a.flags as Array).size()
		var flags_b: int = (b.flags as Array).size()
		if flags_a != flags_b:
			return flags_a > flags_b
		var pos_a: Vector3 = a.position
		var pos_b: Vector3 = b.position
		return pos_a.x < pos_b.x or (pos_a.x == pos_b.x and pos_a.z < pos_b.z))

## One crossing on two lines: where, the numbers and flags; then its roads.
static func format(row: Dictionary) -> String:
	var pos: Vector3 = row.position
	var flag_text: String = ", ".join(row.flags) if not (row.flags as Array).is_empty() else "ok"
	if row.get("kind", "") == "joint":
		return "x %.0f z %.0f (y %.1f)  joint  bend %.0f°  %s  step %.2f  [%s]\n    %s" % [
			pos.x, pos.z, pos.y, row.bend, row.outcome, row.step, flag_text, " | ".join(row.members)]
	var capped_text: String = "" if (row.capped as Array).is_empty() else "  capped %s" % ", ".join(row.capped)
	return "x %.0f z %.0f (y %.1f)  arms %d  min %.0f°  step %.2f  tilt %.2f  size %.1f m  stretch %.1f%s  [%s]\n    %s" % [
		pos.x, pos.z, pos.y, row.arms, row.min_angle, row.step, row.tilt, row.size, row.stretch,
		capped_text, flag_text, " | ".join(row.members)]

## Counts per flag over `rows`.
static func summary(rows: Array[Dictionary]) -> String:
	var counts: Dictionary[String, int] = {}
	var flagged: int = 0
	for row: Dictionary in rows:
		if not (row.flags as Array).is_empty():
			flagged += 1
		for flag: String in row.flags:
			counts[flag] = counts.get(flag, 0) + 1
	var parts: Array[String] = []
	for flag: String in counts:
		parts.append("%s %d" % [flag, counts[flag]])
	var joints: int = 0
	for row: Dictionary in rows:
		joints += 1 if row.get("kind", "") == "joint" else 0
	var listed: String = "%d crossings" % (rows.size() - joints) + ("" if joints == 0 else ", %d joints" % joints)
	return "%s, %d flagged%s" % [listed, flagged, "" if parts.is_empty() else " (%s)" % ", ".join(parts)]
#endregion

## "3170,1187" -> Vector2(3170, 1187); null when malformed.
static func _parse_point(text: String) -> Variant:
	var parts: PackedStringArray = text.split(",")
	if parts.size() != 2 or not parts[0].strip_edges().is_valid_float() or not parts[1].strip_edges().is_valid_float():
		return null
	return Vector2(float(parts[0]), float(parts[1]))
