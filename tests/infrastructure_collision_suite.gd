extends RefCounted

var failures: int = 0
var passed: int = 0
var tree: SceneTree

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func settle() -> void:
	# Rail meshes (PathMesh3D) rebuild in internal process; physics sees new collision the following tick.
	for frame: int in range(4):
		await tree.process_frame
	await tree.physics_frame

func ray_at(host: Node3D, point: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 6.0, point - Vector3.UP * 6.0, 1)
	return host.get_world_3d().direct_space_state.intersect_ray(query)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	for test: StringName in [&"test_roads", &"test_road_type_profile", &"test_mud_and_cobbles", &"test_rails", &"test_player"]:
		if await call(test) != true:
			check(false, "%s aborted" % test)
	print("Infrastructure collision tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

## A curved, sloped road: its generated mesh has collision at the road surface along the whole curve,
## and rebuilds it when the curve changes.
func test_roads() -> bool:
	if GameTypes.ensure_initialized() != OK:
		return false
	for key: String in ["rural_road", "dirt_path"]:
		var data := RoadData.of(1, key)
		data.autosmooth = false
		for pos: Vector3 in [Vector3(30, 20, 15), Vector3(40, 24, -15), Vector3(65, 26, -25)]:
			data.add_node(RoadNode.of(data.nodes.size(), pos, data))
		data.build_curve()
		var road := RoadWay3D.of(data)
		tree.root.add_child(road)
		await settle()
		var shape: CollisionShape3D = road.get_road_mesh().get_node("Body/Shape")
		check(shape.shape is ConcavePolygonShape3D, "%s has trimesh collision" % key)
		var curve: Curve3D = data.curve
		for fraction: float in [0.1, 0.3, 0.5, 0.7, 0.9]:
			var pos: Vector3 = curve.sample_baked(curve.get_baked_length() * fraction)
			var hit: Dictionary = ray_at(road, pos)
			check(not hit.is_empty(), "Curved and sloped %s has a physical surface at %.1f" % [key, fraction])
			if not hit.is_empty():
				check(absf(hit.position.y - pos.y) < 0.5, "Collision follows the rendered road height")
		# Curve edits must replace collision, rather than retaining a baked snapshot.
		data.nodes[1].position = Vector3(40, 27, -15)
		data.build_curve()
		await settle()
		var point: Vector3 = data.curve.sample_baked(data.curve.get_baked_length() * 0.5)
		var edited_hit: Dictionary = ray_at(road, point)
		check(not edited_hit.is_empty() and absf(edited_hit.position.y - point.y) < 0.5, "Collision rebuilds after editing a curve")
		road.free()
	return true

func test_road_type_profile() -> bool:
	if GameTypes.ensure_initialized() != OK:
		return false
	var rural := GameTypes.get_road_type("rural_road")
	var dirt := GameTypes.get_road_type("dirt_path")
	check(rural != null and dirt != null and rural != dirt, "Road catalog loads both existing road types")
	if rural == null:
		return false
	# Surfaces for generated roads, from game/jsondata/road_textures.json.
	check(rural.texture != null and rural.texture.key == "rural_road" and rural.texture.metres.is_equal_approx(Vector2(5.5, 11.0))
		and rural.texture.directional, "The rural road lies its asphalt once across, 11 m along: %s" % rural.texture)
	check(rural.shoulder != null and rural.shoulder.key == "shoulder_rural", "Rural roads get the rural shoulder: %s" % rural.shoulder)
	var cobbles := GameTypes.get_road_type("cobblestone_road")
	check(cobbles != null and cobbles.shoulder != null and cobbles.shoulder.key == "shoulder_city", "Cobblestone roads get the city shoulder")
	check(cobbles != null and cobbles.slope != null and cobbles.slope.key == "slope_grass", "Even in town the slope is grass")
	check(cobbles != null and cobbles.shoulder.directional and cobbles.shoulder.metres.is_equal_approx(Vector2(0.5, 2.0)),
		"The concrete shoulder lies once across its 0.5 m, 2 m along")
	# Tints from the config: a number is grey, [r, g, b] a colour; none is white.
	check(cobbles != null and cobbles.texture.tint.is_equal_approx(Color(0.8, 0.8, 0.8)), "Cobbles are darkened to 0.8: %s" % cobbles.texture.tint)
	# The slope grass is the terrain's own texture, so it stays as it is to match the landscape.
	check(rural.slope.tint == Color.WHITE, "The slope grass is untinted, like the terrain: %s" % rural.slope.tint)
	check(rural.texture.tint == Color.WHITE, "Untinted textures stay white")
	check(RoadMeshBuilder.material(rural.slope).albedo_color == rural.slope.tint, "The plain material carries the tint")
	check(InfrTypesLoader._tint_of(0.5) == Color(0.5, 0.5, 0.5) and InfrTypesLoader._tint_of([1, 0.5, 0]) == Color(1, 0.5, 0)
		and InfrTypesLoader._tint_of("dark") == null and InfrTypesLoader._tint_of([1, 1]) == null and InfrTypesLoader._tint_of(3) == null,
		"Tints are a number or [r, g, b] from 0 to 2")
	for road_type: RoadType in GameTypes.road_types.values():
		for surface: RoadTexture in [road_type.texture, road_type.shoulder, road_type.slope, road_type.edge]:
			check(surface != null and surface.has_map(RoadTexture.ALBEDO) and surface.has_map(RoadTexture.NORMAL)
				and surface.has_map(RoadTexture.ROUGHNESS), "%s: albedo, normal and roughness exist for %s" % [road_type.key, surface])
	check(rural.texture.map_path(RoadTexture.ALBEDO) == "res://assets/textures/roads/rural_road/rural_road_d.png", "Map paths follow the cutter's naming")
	check(rural.texture.has_map(RoadTexture.OCCLUSION) and not dirt.texture.has_map(RoadTexture.OCCLUSION), "AO only where the source had it")
	var data := RoadData.of(1, "legacy_road")
	check(data.get_road_type() == rural, "Legacy road types fall back to the rural profile")
	data.curve = Curve3D.new()
	data.curve.add_point(Vector3.ZERO)
	data.curve.add_point(Vector3(0, 0, -20))
	var width := rural.drivable_width_metres
	var height := rural.mesh_height_metres
	rural.drivable_width_metres = 8.0
	rural.mesh_height_metres = 0.45
	var road := RoadWay3D.of(data)
	rural.drivable_width_metres = width
	rural.mesh_height_metres = height
	if road == null:
		return false
	tree.root.add_child(road)
	await settle()
	var centre := ray_at(road, Vector3(0, 0, -10))
	var edge := ray_at(road, Vector3(3.5, 0, -10))
	check(not centre.is_empty() and absf(centre.position.y - 0.45) < 0.01, "Mesh height raises the spawned road surface")
	check(not edge.is_empty() and absf(edge.position.y - 0.45) < 0.01, "Drivable width extends the surfaced collision")
	var path := road.get_path_3d()
	var route := RoadVehicleRoute.new()
	check(route.assign([path]) and route.sample_ahead(5.0).is_equal_approx(Vector3(0, 0, -5)), "Automatic routes still sample the centre spline")
	road.free()
	return true

func test_mud_and_cobbles() -> bool:
	if GameTypes.ensure_initialized() != OK:
		return false
	for key: String in ["cobblestone_road", "mud_road"]:
		var data := RoadMapper.road_from_data_json({
			"num": 2,
			"type": key,
			"points": [{"pos": [0, 0, 0]}, {"pos": [0, 0, -24]}],
		})
		var definition := data.get_road_type()
		if definition == null or definition.key != key:
			return false
		var road := RoadWay3D.of(data)
		if road == null:
			return false
		tree.root.add_child(road)
		await settle()
		# The edge blend shader (on by default) gets the maps as shader parameters.
		var material := road.get_road_mesh().mesh.surface_get_material(RoadMeshBuilder.ROADWAY_SURFACE) as ShaderMaterial
		check(material != null and material.get_shader_parameter("road_normal") != null and material.get_shader_parameter("road_roughness") != null,
			"%s spawns with normal and roughness maps" % key)
		var centre := ray_at(road, Vector3(0.0, 0.0, -10.0))
		var wheel := ray_at(road, Vector3(0.99, 0.0, -10.0))
		check(not centre.is_empty() and absf(centre.position.y - definition.mesh_height_metres) < 0.01,
			"%s supports collision at the catalog height" % key)
		# The generated roadway is flat; mud ruts are only in its texture now.
		check(not wheel.is_empty(), "%s supports collision at the wheel track" % key)
		road.free()
	return true

func test_rails() -> bool:
	if GameTypes.ensure_initialized() != OK:
		return false
	var expected_gauges: Dictionary = {"NORMAL_GAUGE": 1435, "1000_MM": 1000, "750_MM": 750, "600_MM": 600}
	check(GameTypes.rail_types.keys().size() == expected_gauges.size(), "Rail catalog lists every gauge used by the maps")
	for key: String in expected_gauges:
		var definition: RailType = GameTypes.rail_types.get(key)
		check(definition != null and definition.gauge_mm == expected_gauges[key] and definition.rail_head_height_metres > 0.0, "%s loads its gauge and rail height" % key)
	check(GameTypes.get_rail_type("1067_MM").key == InfrType.GAUGE_1000_MM, "Legacy 1067 mm tracks use the metre-gauge definition")
	check(GameTypes.get_rail_type("UNKNOWN").key == InfrTypesLoader.DEFAULT_RAIL_TYPE, "Unknown gauges fall back to standard gauge")
	for key: String in ["NORMAL_GAUGE", "750_MM", "600_MM"]:
		var rail: RailTrack3D = GameTypes.get_rail_type(key).scene.instantiate()
		rail.position = Vector3(0, 25, 0)
		var curve := Curve3D.new()
		curve.add_point(Vector3.ZERO)
		curve.add_point(Vector3(0, 0, -40))
		rail.curve = curve
		tree.root.add_child(rail)
		await settle()
		var path: Path3D = rail.get_child(0)
		var centre: Vector3 = path.to_global(Vector3(0, 0, -20))
		check(not ray_at(rail, centre).is_empty(), "Rail bedding supports collision for %s" % key)
		var bedding: PathMesh3D = rail.get_bed_mesh()
		check(bedding.collision_mode == PathMesh3D.COLLISION_MODE_TRIMESH, "Visible bedding has collision")

		# Walking uses bedding only; individual rails and sleepers have no collision.
		var tracks: PathMesh3D = rail.get_child(1)
		check(tracks.collision_mode == PathMesh3D.COLLISION_MODE_NONE, "Rails and sleepers are visual only")
		var track := RailTrackData.new()
		track.curve = curve
		track.hideFill = true
		rail.track = track
		await settle()
		check(not bedding.visible and bedding.collision_mode == PathMesh3D.COLLISION_MODE_NONE, "Hidden bedding has no invisible collision")
		check(tracks.collision_mode == PathMesh3D.COLLISION_MODE_NONE, "Hidden bedding does not enable track collision")
		check(ray_at(rail, centre).is_empty(), "Removing bedding leaves no rail or sleeper collision behind")

		# Restoring bedding must restore the walkable surface without solid tracks.
		track.hideFill = false
		rail.track = track
		await settle()
		check(bedding.visible and not ray_at(rail, centre).is_empty(), "Bedding collision can be restored")
		rail.free()
	return true

func test_player() -> bool:
	var data := RoadData.of(3, "rural_road")
	data.add_node(RoadNode.of(0, Vector3(0, 10, 0), data))
	data.add_node(RoadNode.of(1, Vector3(0, 10, -24), data))
	data.build_curve()
	var road := RoadWay3D.of(data)
	tree.root.add_child(road)
	await settle()
	var outer: PlayerAvatar = load("res://scenes/subscenes/player.tscn").instantiate()
	var player: BasicFpsPlayer = outer.walking_body
	player.position = Vector3(0, 14, -10)
	var previous_player: PlayerAvatar = GlobalState.player
	var previous_camera: Camera3D = GlobalState.active_cam
	tree.root.add_child(outer)
	check(not player.get_node("PlayerCollisionShape").disabled, "Actual player collider is enabled")
	check(player.get_collision_mask_value(1), "Actual player scans the generated surface layer")
	for frame: int in range(180):
		await tree.physics_frame
	check(player.is_on_floor(), "Actual player lands on road without terrain present")
	check(player.global_position.y > 10.0 and player.global_position.y < 10.5, "Player stands on the road surface, not a terrain-height query")
	outer.free()
	GlobalState.player = previous_player
	GlobalState.active_cam = previous_camera
	road.free()
	return true
