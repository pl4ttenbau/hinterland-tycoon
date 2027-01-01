## godot --headless --path . --script res://tests/gps_cursor_test.gd -- --no-mcp
extends Node

const UtmProjection = preload("res://game/gamescripts/utils/utm_projection.gd")

class FixtureCursor:
	extends WorldCursor3D
	var metadata: MapSizeAndPosData
	var terrain_fixture: Terrain3D
	func get_map_size_pos_dto_in_editor(_report_missing: bool = true) -> MapSizeAndPosData:
		return metadata
	func get_editor_terrain(_report_missing: bool = true) -> Terrain3D:
		return terrain_fixture

var failures: int = 0
var checks: int = 0

func _ready() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	get_tree().create_timer(30.0).timeout.connect(func() -> void: get_tree().quit(1))
	for method: String in ["test_conversion", "test_projected_conversion", "test_mpsb_harz_projection", "test_utm_zones", "test_projected_metadata", "test_input", "test_cursor", "test_world_lookup", "test_slope", "test_industry_marker"]:
		check(call(method) == true, method + " completes without a runtime error")
	print("GPS cursor tests: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

func test_conversion() -> bool:
	var map := MapSizeAndPosData.of_dict({
		"longLat": {"topLeft": [54.0, 18.0], "bottomRight": [53.0, 20.0]},
		"rasterSize": [5, 3], "rasterOffset": [-2, 7]})
	check(WorldUtils.gps_coords_to_map_pos([54.0, 18.0], map) == Vector2(-2, 7), "NW is the raster offset")
	check(WorldUtils.gps_coords_to_map_pos([53.0, 20.0], map) == Vector2(2, 9), "SE is last sample, not one sample beyond")
	check(WorldUtils.gps_coords_to_map_pos([54.0, 20.0], map) == Vector2(2, 7), "East changes X only")
	check(WorldUtils.gps_coords_to_map_pos([53.0, 18.0], map) == Vector2(-2, 9), "South changes Z only")
	check(WorldUtils.gps_coords_to_map_pos([53.75, 18.25], map) == Vector2(-1.5, 7.5), "Fractional placement is retained on a rectangular raster")
	check(not WorldUtils.gps_coords_to_map_pos([54.1, 18.0], map).is_finite(), "Out-of-map positions fail instead of clamping")
	check(not WorldUtils.gps_coords_to_map_pos([], map).is_finite(), "Missing coordinates fail")
	check(not WorldUtils.gps_coords_to_map_pos([53.5, 19.0], null).is_finite(), "Missing map fails")
	var spacing := 1.3
	check(WorldUtils.world_pos_to_gps_coords(Vector2(-2, 7) * spacing, spacing, map) == [54.0, 18.0], "Inverse accepts the rounded northwest world position")
	check(WorldUtils.world_pos_to_gps_coords(Vector2(2, 9) * spacing, spacing, map) == [53.0, 20.0], "Inverse accepts the rounded southeast world position")
	var fractional: Array[float] = WorldUtils.world_pos_to_gps_coords(Vector2(-1.5, 7.5) * spacing, spacing, map)
	check(fractional.size() == 2 and is_equal_approx(fractional[0], 53.75) and is_equal_approx(fractional[1], 18.25), "Inverse keeps fractional position, raster offset and spacing")
	check(WorldUtils.world_pos_to_gps_coords(Vector2(3, 9) * spacing, spacing, map).is_empty(), "Inverse rejects positions outside the map")
	check(WorldUtils.world_pos_to_gps_coords(Vector2.ZERO, 0.0, map).is_empty(), "Inverse rejects zero spacing")
	map.long_lat.bottomRight[0] = 54.0
	check(not WorldUtils.gps_coords_to_map_pos([54.0, 19.0], map).is_finite(), "Zero-height GPS extent fails")
	check(WorldUtils.world_pos_to_gps_coords(Vector2(0, 8), 1.0, map).is_empty(), "Inverse rejects degenerate metadata")
	var gdansk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/gdansk/jsondata/mapinfo.json"))
	var actual := MapSizeAndPosData.of_dict(gdansk["sizeAndPos"])
	check(actual.projected_bounds == null, "Legacy metadata has no projection")
	var actual_offset := Vector2(actual.raster_offset[0], actual.raster_offset[1])
	check(WorldUtils.gps_coords_to_map_pos([54.37, 18.66], actual) == actual_offset, "Gdansk NW")
	check(WorldUtils.gps_coords_to_map_pos([54.0465, 19.213], actual) == actual_offset + Vector2(3599, 3599), "Gdansk SE")
	var town := WorldUtils.gps_coords_to_map_pos([54.2146299, 19.1150846], actual)
	check(town.distance_to(actual_offset + Vector2(2961.75312, 1728.52238)) < 0.02, "Nowy Dwor GPS matches the heightmap sample grid")
	var origin_coords: Array[float] = WorldUtils.world_pos_to_gps_coords(Vector2.ZERO, 1.0, actual)
	check(origin_coords.size() == 2 and "%.6f, %.6f" % origin_coords == "54.208205, 18.936577", "Gdansk cursor at the saved world origin")
	return true

func _check_gps(actual: Array[float], expected: Array[float], message: String) -> void:
	# Do not use Vector2 for decimal degrees: it loses precision near the poles.
	check(actual.size() == 2 and absf(actual[0] - expected[0]) < 0.0000001 \
		and absf(actual[1] - expected[1]) < 0.0000001, message + " (got %s)" % [actual])

func test_projected_conversion() -> bool:
	var map_data := MapData.parse("franzburger")
	check(map_data != null and map_data.size_and_pos != null, "Read Franzburger's actual map metadata")
	if map_data == null or map_data.size_and_pos == null:
		return false
	var map := map_data.size_and_pos
	check(map.projected_bounds != null and map.projected_bounds.crs == "EPSG:25832", "Projected CRS loads from mapinfo.json")
	check(WorldUtils.gps_map_validation_error(map).is_empty(), "Franzburger projected metadata is valid")
	# The calibrated terrain's vertex spacing is 1.0; these references are from
	# independent georeferencing, not from the inverse function under test.
	var landmarks: Array = [
		["Liebitz", [54.39951, 13.21327], Vector2(1287.88, -964.08)],
		["Poseritz church", [54.29811, 13.27669], Vector2(1574.14, -306.49)],
		["Klein Stubben chalk pit", [54.32395, 13.31692], Vector2(1719.68, -487.36)]
	]
	for landmark: Array in landmarks:
		var gps: Array[float] = []
		gps.assign(landmark[1])
		var pos := WorldUtils.gps_coords_to_map_pos(gps, map)
		check(pos.distance_to(landmark[2]) < 0.02, "%s: calibrated position %v" % [landmark[0], pos])
		print("%s: X %.5f, Z %.5f" % [landmark[0], pos.x, pos.y])
		_check_gps(WorldUtils.world_pos_to_gps_coords(pos, 1.0, map), gps, landmark[0] + " GPS round trip")
	# Independent PROJ coordinates of all four sample-centre corners. The NE
	# longitude lies east of longLat.bottomRight: longLat is not a GPS crop.
	var corners: Array = [
		[[54.459841853857, 12.394524813600], Vector2(-1900, -1193)],
		[[54.422009793304, 13.544289587582], Vector2(2559, -1193)],
		[[54.101118191914, 12.365130776559], Vector2(-1900, 1192)],
		[[54.063779142066, 13.505011477550], Vector2(2559, 1192)]
	]
	for corner: Array in corners:
		var gps: Array[float] = []
		gps.assign(corner[0])
		var sample: Vector2 = corner[1]
		var spacing := 1.3
		var pos := WorldUtils.gps_coords_to_map_pos(gps, map)
		check(pos.distance_to(sample) < 0.001, "GPS corner maps to outer sample centre %v" % sample)
		var inverse := WorldUtils.world_pos_to_gps_coords(sample * spacing, spacing, map)
		_check_gps(inverse, gps, "Corner inverse with non-unit vertex spacing")
		check(WorldUtils.gps_coords_to_map_pos(inverse, map).distance_to(sample) < 0.001, "Corner round trip stays inside")
		var rounded := WorldUtils.gps_coords_str_to_float_arr("%.6f, %.6f" % inverse)
		check(WorldUtils.gps_coords_to_map_pos(rounded, map).distance_to(sample) < 0.01, "Six-decimal cursor text stays at the boundary")
	# Geographic coordinates intentionally inside the legacy rectangle but
	# beyond the actual projected north/south boundaries.
	# Also check points two metres beyond each projected edge (from PROJ).
	for raw_gps: Array in [
		[54.45, 13.33], [54.08, 12.40],
		[54.280484924993, 12.379716753766], [54.242898422317, 13.524573958059],
		[54.445992285598, 12.856177399120], [54.087413573020, 12.822804894573]
	]:
		var outside_gps: Array[float] = []
		outside_gps.assign(raw_gps)
		check(not WorldUtils.gps_coords_to_map_pos(outside_gps, map).is_finite(), "Reject GPS outside projected raster: %s" % [outside_gps])
	for pos: Vector2 in [Vector2(-1901, 0), Vector2(2560, 0), Vector2(0, -1194), Vector2(0, 1193)]:
		check(WorldUtils.world_pos_to_gps_coords(pos, 1.0, map).is_empty(), "Reject world position outside sample centres: %v" % pos)
	var interior := Vector2(-410.375, 723.625)
	var spacing := 2.75
	var gps := WorldUtils.world_pos_to_gps_coords(interior * spacing, spacing, map)
	check(WorldUtils.gps_coords_to_map_pos(gps, map).distance_to(interior) < 0.001, "Fractional sample/world round trip respects offset and spacing")
	check(WorldUtils.world_pos_to_gps_coords(Vector2.ZERO, 0.0, map).is_empty(), "Projected inverse rejects invalid spacing")
	map.long_lat = null
	check(WorldUtils.gps_coords_to_map_pos([54.39951, 13.21327], map).distance_to(Vector2(1287.88, -964.08)) < 0.02, "Projected-only metadata does not require longLat")
	return true

func test_mpsb_harz_projection() -> bool:
	# PROJ inverses of independently terrain-fitted UTM sample centres. These
	# test the coordinate conversion and raster convention, not survey accuracy.
	var cases: Array = [
		["mpsb", 3072, [
			[[54.0756823879, 13.1572047331], Vector2.ZERO],
			[[53.6960085364, 13.7241976853], Vector2(3071, 3071)],
			[[53.9324971519, 13.2419642375], Vector2(500.25, 1200.75)]
		]],
		["harzmountains", 4096, [
			[[51.9077105708, 10.5453634138], Vector2.ZERO],
			[[51.7086106515, 10.8518480904], Vector2(4095, 4095)],
			[[51.8501457901, 10.5817806787], Vector2(500.25, 1200.75)]
		]]
	]
	for fixture: Array in cases:
		var key: String = fixture[0]
		var size: int = fixture[1]
		var map_data := MapData.parse(key)
		if map_data == null or map_data.size_and_pos == null:
			check(false, key + " metadata loads")
			continue
		var map := map_data.size_and_pos
		check(map.projected_bounds != null and map.projected_bounds.crs == "EPSG:25832", key + " uses UTM 32N")
		check(map.raster_size == [size, size] and map.raster_offset == [0, 0], key + " preserves original raster size and offset")
		for point: Array in fixture[2]:
			var gps: Array[float] = []
			gps.assign(point[0])
			var sample: Vector2 = point[1]
			var actual := WorldUtils.gps_coords_to_map_pos(gps, map)
			check(actual.distance_to(sample) < 0.001, key + " projected sample %v" % sample)
			_check_gps(WorldUtils.world_pos_to_gps_coords(sample, 1.0, map), gps, key + " inverse projected sample %v" % sample)
	return true

func test_utm_zones() -> bool:
	# Independent PROJ references, including another zone, the southern
	# hemisphere's false northing and a zone extending across the antimeridian.
	var references: Array = [
		["EPSG:25832", [54.39951, 13.21327], [773447.334007, 6036153.918242]],
		["EPSG:32634", [54.2146299, 19.1150846], [377088.088610651, 6009042.258446638]],
		["EPSG:32756", [-33.8688, 151.2093], [334368.633648097, 6250948.345385009]],
		["EPSG:32660", [0.0, -179.9], [845121.945909950, 0.0]]
	]
	for reference: Array in references:
		var crs: String = reference[0]
		var gps: Array[float] = []
		var utm: Array[float] = []
		gps.assign(reference[1])
		utm.assign(reference[2])
		var actual := UtmProjection.gps_to_utm(gps, crs)
		check(actual.size() == 2 and absf(actual[0] - utm[0]) < 0.01 and absf(actual[1] - utm[1]) < 0.01, crs + " matches PROJ (got %s)" % [actual])
		_check_gps(UtmProjection.utm_to_gps(utm, crs), gps, crs + " inverse matches PROJ")
		_check_gps(UtmProjection.utm_to_gps(actual, crs), gps, crs + " round trip")
	check(UtmProjection.gps_to_utm([85.0, 13.0], "EPSG:32632").is_empty(), "Reject latitude outside UTM coverage")
	check(UtmProjection.gps_to_utm([NAN, 13.0], "EPSG:25832").is_empty(), "Reject non-finite GPS")
	check(UtmProjection.gps_to_utm([54.0, 13.0], "EPSG:3857").is_empty(), "Reject unsupported CRS")
	return true

func test_projected_metadata() -> bool:
	var fixture := {
		"longLat": {"topLeft": [54.0, 18.0], "bottomRight": [53.0, 20.0]},
		"rasterSize": [5, 3], "rasterOffset": [-2, 7]
	}
	# A declared but unusable projection is an error, never a fallback to longLat.
	for invalid: Variant in [
		null, {}, "EPSG:25832",
		{"crs": "EPSG:3857", "topLeft": [720000, 6040000], "bottomRight": [783700, 6000000], "pixelReference": "sampleCenters"},
		{"crs": "EPSG:25832", "topLeft": [720000, 6040000], "bottomRight": [783700, 6000000], "pixelReference": "pixelEdges"},
		{"crs": "EPSG:25832", "topLeft": [720000], "bottomRight": [783700, 6000000], "pixelReference": "sampleCenters"},
		{"crs": "EPSG:25832", "topLeft": [720000, 6040000], "bottomRight": [720000, 6000000], "pixelReference": "sampleCenters"},
		{"crs": "EPSG:25832", "topLeft": [720000, INF], "bottomRight": [783700, 6000000], "pixelReference": "sampleCenters"}
	]:
		fixture["projectedBounds"] = invalid
		var map := MapSizeAndPosData.of_dict(fixture)
		check(not WorldUtils.gps_map_validation_error(map).is_empty(), "Invalid declared projection fails validation: %s" % [invalid])
		check(not WorldUtils.gps_coords_to_map_pos([53.5, 19.0], map).is_finite(), "No silent geographic fallback")
		check(WorldUtils.world_pos_to_gps_coords(Vector2(0, 8), 1.0, map).is_empty(), "Invalid projected inverse fails safely")
	return true

func test_input() -> bool:
	check(WorldUtils.gps_coords_str_to_float_arr(" 54.21463, 19.11508 ") == [54.21463, 19.11508], "Decimal coordinates parse with whitespace")
	check(WorldUtils.gps_coords_str_to_float_arr("-12.5, -45.25") == [-12.5, -45.25], "Signed decimal coordinates parse")
	for value: String in ["", "54.2", "54.2,", "hello,19", "54,19,1", "91,19", "54,181", "NaN,19", "54,inf"]:
		check(WorldUtils.gps_coords_str_to_float_arr(value).is_empty(), "Reject invalid GPS: " + value)
	return true

func test_cursor() -> bool:
	var terrain := Terrain3D.new()
	terrain.vertex_spacing = 10.0
	get_tree().root.add_child(terrain)
	var image := Image.create(256, 256, false, Image.FORMAT_RF)
	image.fill(Color(-3.5, 0, 0, 1))
	terrain.data.import_images([image, null, null], Vector3.ZERO, 0.0, 1.0)
	var parent := Node3D.new()
	get_tree().root.add_child(parent)
	parent.position = Vector3(100, 12, -200)
	var cursor := FixtureCursor.new()
	parent.add_child(cursor)
	var current_gps_usage: int = 0
	for property: Dictionary in cursor.get_property_list():
		if property.name == "gps_current_gps":
			current_gps_usage = property.usage
			break
	var expected_usage: int = PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_READ_ONLY
	var usage_mask: int = expected_usage | PROPERTY_USAGE_STORAGE
	check((current_gps_usage & usage_mask) == expected_usage, "Current GPS is read-only in the Inspector and not stored (usage %d)" % current_gps_usage)
	cursor.terrain_fixture = terrain
	cursor.metadata = MapSizeAndPosData.of_dict({
		"longLat": {"topLeft": [54.0, 18.0], "bottomRight": [53.0, 20.0]},
		"rasterSize": [5, 3], "rasterOffset": [2, 3]})
	var previous_world: WorldMapScene = GlobalState.world_container
	GlobalState.world_container = null
	# A projected S-hemisphere fixture centred on the independent Sydney UTM
	# reference, using the existing 10-unit spaced terrain and transformed parent.
	var legacy_metadata := cursor.metadata
	cursor.metadata = MapSizeAndPosData.of_dict({
		"projectedBounds": {"crs": "EPSG:32756", "pixelReference": "sampleCenters",
			"topLeft": [334168.633648097, 6251048.345385009],
			"bottomRight": [334568.633648097, 6250848.345385009]},
		"rasterSize": [5, 3], "rasterOffset": [2, 3]})
	cursor.gps_coords = "-33.8688, 151.2093"
	cursor.do_apply_gps_coords_pos()
	check(cursor.global_position.is_equal_approx(Vector3(40, -3.5, 40)), "Projected cursor uses terrain height, offset, spacing, and global position")
	check(cursor.gps_current_gps == "-33.868800, 151.209300", "Projected current GPS reverses editor placement")
	cursor.metadata = legacy_metadata
	cursor.gps_coords = "53.5,19"
	cursor.do_apply_gps_coords_pos()
	check(cursor.global_position.is_equal_approx(Vector3(40, -3.5, 40)), "Editor cursor uses terrain height, spacing and global position without runtime world")
	check(cursor.gps_current_gps == "53.500000, 19.000000", "Current GPS reverses placement through a transformed parent")
	cursor.global_position.y = 100.0
	check(cursor.gps_current_gps == "53.500000, 19.000000", "Height does not affect current GPS")
	cursor.do_place_on_ground()
	check(is_equal_approx(cursor.global_position.y, -3.5), "Place On Ground accepts negative elevations")
	var unchanged: Vector3 = cursor.global_position
	cursor.gps_coords = "invalid"
	cursor.do_apply_gps_coords_pos()
	check(cursor.global_position == unchanged, "Bad text never teleports the cursor")
	cursor.global_position.x = 50.0
	check(cursor.gps_current_gps == "53.500000, 19.500000", "Moving the marker refreshes GPS independently of the input")
	cursor.global_position.z = 60.0
	check(cursor.gps_current_gps == "Outside map bounds", "Cursor reports positions outside the GPS rectangle")
	cursor.global_position = unchanged
	cursor.gps_coords = "53.5,19"
	cursor.metadata = null
	check(cursor.gps_current_gps == "GPS unavailable", "Cursor reports missing map metadata")
	cursor.do_apply_gps_coords_pos()
	check(cursor.global_position == unchanged, "Missing metadata never teleports the cursor")
	cursor.metadata = MapSizeAndPosData.of_dict({
		"longLat": {"topLeft": [54.0, 18.0], "bottomRight": [53.0, 20.0]},
		"rasterSize": [5, 3], "rasterOffset": [5000, 5000]})
	cursor.do_apply_gps_coords_pos()
	check(cursor.global_position == unchanged, "Missing terrain height never teleports the cursor")
	GlobalState.world_container = previous_world
	parent.free()
	terrain.free()
	return true

func test_world_lookup() -> bool:
	var world := WorldMapScene.new()
	world.map_key = "gdansk"
	var nested := Node3D.new()
	world.add_child(nested)
	var cursor := WorldCursor3D.new()
	nested.add_child(cursor)
	var terrain := Terrain3D.new()
	terrain.name = "TerrainWithCustomName"
	nested.add_child(terrain)
	world.terrain = terrain
	check(cursor.get_editor_terrain() == terrain, "Exported world terrain is preferred")
	world.terrain = null
	check(cursor.get_editor_terrain() == terrain, "Nested, unowned terrain with a custom name is found")
	var metadata := cursor.get_map_size_pos_dto_in_editor()
	check(metadata != null and metadata.raster_size == [3600, 3600], "Owning world provides GPS metadata")
	world.map_key = "nonexistent_gps_test_map"
	check(cursor.get_map_size_pos_dto_in_editor() == null, "Missing map returns null safely")
	world.free()
	return true

## On a slope the ground between two terrain points is a blend of them, not the height of one of them
## (Terrain3D 1.1.0: get_surface_height() blends, get_height() no longer does). The ramp rises 1 m per
## terrain point along X; the points are 10 m apart, so 34 m is 3.4 m up.
func test_slope() -> bool:
	var previous_world: WorldMapScene = GlobalState.world_container
	var world := WorldMapScene.new()
	var terrain := Terrain3D.new()
	terrain.vertex_spacing = 10.0
	world.add_child(terrain)
	world.terrain = terrain
	get_tree().root.add_child(world)
	var image := Image.create(256, 256, false, Image.FORMAT_RF)
	for x: int in range(256):
		image.fill_rect(Rect2i(x, 0, 1, 256), Color(x, 0, 0, 1))
	terrain.data.import_images([image, null, null], Vector3.ZERO, 0.0, 1.0)
	var height: float = world.get_height_at(Vector3(34, 0, 47))
	check(absf(height - 3.4) < 0.01, "The ground between terrain points is blended: %f" % height)
	var marker := IndustryPlaceholder.new()
	world.add_child(marker)
	marker.global_position = Vector3(76, 50, 23)
	marker.do_place_on_ground()
	check(absf(marker.global_position.y - 7.6) < 0.01, "Place On Ground hits the slope: %f" % marker.global_position.y)
	check(not is_finite(world.get_height_at(Vector3(50000, 0, 50000))), "Off the terrain there is no height")
	world.free()
	GlobalState.world_container = previous_world
	return true

## Industry placeholders share the cursor's Place On Ground (AbstractWorldMarker3D, 2026-12-08): they
## find the terrain of the world map they sit in, and keep their height where there is no terrain.
func test_industry_marker() -> bool:
	# Entering the tree registers the map as the running world; put the old one back at the end.
	var previous_world: WorldMapScene = GlobalState.world_container
	var world := WorldMapScene.new()
	var terrain := Terrain3D.new()
	world.add_child(terrain)
	world.terrain = terrain
	get_tree().root.add_child(world)
	var image := Image.create(256, 256, false, Image.FORMAT_RF)
	image.fill(Color(2.25, 0, 0, 1))
	terrain.data.import_images([image, null, null], Vector3.ZERO, 0.0, 1.0)
	var industries := Node3D.new()
	world.add_child(industries)
	var marker := IndustryPlaceholder.new()
	industries.add_child(marker)
	check(marker is AbstractWorldMarker3D, "Industry placeholders are world markers")
	check(marker.get_editor_terrain() == terrain, "An industry marker finds its map's terrain")

	marker.global_position = Vector3(30, 50, 40)
	marker.do_place_on_ground()
	check(marker.global_position.is_equal_approx(Vector3(30, 2.25, 40)), "Place On Ground drops an industry marker onto the terrain")
	marker.global_position = Vector3(50000, 7, 50000)
	marker.do_place_on_ground()
	check(marker.global_position.y == 7.0, "Without terrain below, the marker keeps its height")
	world.free()
	GlobalState.world_container = previous_world
	return true
