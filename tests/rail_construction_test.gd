## Run the construction workflow with real world services, rail scenes, and terrain emitters.
## godot --headless --path . res://tests/rail_construction_test.tscn -- --no-mcp
extends Node

const Grass = preload("res://game/gamescripts/nodes/world/terrain_grass.gd")
const Wheat = preload("res://game/gamescripts/nodes/world/terrain_wheat.gd")

var checks: int = 0
var failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().create_timer(25.0).timeout.connect(func(): get_tree().quit(1))
	check(await _test_construction() == true, "Rail construction test completed")
	print("Rail construction: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func _test_construction() -> bool:
	if GameTypes.ensure_initialized() != OK:
		return false
	await get_tree().process_frame
	var services: WorldServicesCoordinator = load("res://scenes/subscenes/world_services.tscn").instantiate()
	add_child(services)
	if services.initialize() != OK:
		return false
	services.world_timer.stop()
	services.passenger_timer.stop()
	UiState.in_main_menu = false
	var player := PlayerAvatar.new()
	player.walking_body = BasicFpsPlayer.new()
	player.add_child(player.walking_body)
	GlobalState.player = player

	# Use a real terrain region and both vegetation layers. The path will cross
	# the X=16 emitter boundary, so adjacent tiles must both receive clearance.
	var world := WorldMapScene.new()
	var terrain := Terrain3D.new()
	world.terrain = terrain
	world.add_child(terrain)
	services.map_spawner.terrain_container = world
	services.map_spawner.add_child(world)
	var camera := Camera3D.new()
	camera.position = Vector3(8, 4, 8)
	add_child(camera)
	terrain.set_camera(camera)
	terrain.data.add_region_blankp(Vector3.ZERO)
	var grass := Grass.new()
	var wheat := Wheat.new()
	for layer: Grass in [grass, wheat]:
		layer.grass_areas = GrassAreaDefinition.new()
		terrain.add_child(layer)
		layer._update_tiles(Vector2i.ZERO)

	# Start at node zero so entering this junction uses reverse travel. The
	# non-chord authored tangent proves the preview preserves authored geometry.
	var approach := RailTrackData.new()
	approach.num = 25
	approach.infr_type_key = "1000_MM"
	var junction := RailNodeData.of(0, Vector3(12, 0.2, 10), approach)
	junction.handle_out = Vector3(-3, 0, 0.3)
	var endpoint := RailJunctionArm.new()
	endpoint.railNode = junction
	junction.fork = endpoint
	approach.add_node(junction, false)
	approach.add_node(RailNodeData.of(1, Vector3(2, 0.2, 10), approach), false)
	approach.build_curve()
	var approach_curve: Curve3D = approach.curve
	services.rails.track_storage.add(approach)
	var fork: RailJunctionData = services.forks.get_fork_at_pos(junction.position)
	var fork_view: RailJunction3D = services.forks.spawn_single_fork(fork)
	fork.refresh_setting()
	var approach_segment := VehiclePathSegment.of_rail(approach.num, Enums.PathDirection.TRACK_NODES_DECREASE)
	var active_path := ActiveRailVehiclePath.of_segment(null, approach_segment)
	add_child(active_path)

	var plan: PlannedTrack = _begin_build(services, fork)
	check(UiState.build_plan == plan and UiState.ui_mode == Enums.UiMode.BUILD_STRUCTURE, "Drawing a track is a building plan")
	_press_key(KEY_ENTER)
	check(UiState.build_plan == plan and not plan.placed and plan.details().begins_with("Click the terrain"),
		"Enter without a point says what to do first")
	var first_click := Vector3(22, 0, 10)
	var second_click := Vector3(31, 0, 17)
	plan.on_terrain_clicked(first_click)
	var preview := plan.get_node_or_null("RailConstructionPreview") as RailTrack3D
	if preview == null:
		return false
	var bedding: PathMesh3D = preview.get_bed_mesh()
	var tint := bedding.material_override as StandardMaterial3D
	check(tint != null and tint.albedo_color.g > tint.albedo_color.r, "Draft ballast has a green material")
	check(bedding.collision_mode == PathMesh3D.COLLISION_MODE_NONE, "Draft ballast has no collision")
	var junction_handle: Vector3 = preview.curve.get_point_out(0)
	plan.on_terrain_clicked(second_click)
	check(preview.curve.point_count == 3 and preview.curve.get_point_out(1) != Vector3.ZERO,
		"The second click smooths the former endpoint into an interior bend")
	check(preview.curve.get_point_position(0) == junction.position
		and preview.curve.get_point_out(0).is_equal_approx(junction_handle)
		and junction_handle.normalized().is_equal_approx(-junction.handle_out.normalized()),
		"Preview stays snapped and tangent to the authored approach")
	check(services.rails.track_storage.get_all().size() == 1 and fork.connected_tracks == [approach.num]
		and player.company.cash == CompanyData.STARTING_CASH
		and not services.rails.track_storage.get_containers().has(preview),
		"Planning leaves the registry, fork, and company balance untouched")
	check(grass._rail_clearance.get_cell(Vector2i.ZERO) == null and wheat._rail_clearance.get_cell(Vector2i.ZERO) == null,
		"Planning leaves grass and wheat coverage untouched")

	# Backspace takes points away, one at a time, and drawing goes on from there.
	var drawn_length: float = plan.length()
	_press_key(KEY_BACKSPACE)
	check(plan.segment_count() == 1 and preview.curve.point_count == 2 and plan.price() == CompanyData.TRACK_SEGMENT_COST
		and preview.curve.get_point_out(0).is_equal_approx(junction_handle), "Backspace takes the last point, its price and its bend away")
	_press_key(KEY_BACKSPACE)
	check(plan.segment_count() == 0 and not is_instance_valid(preview) and UiState.build_plan == plan, "Without points the preview is gone, the plan isn't")
	_press_key(KEY_BACKSPACE)
	_press_key(KEY_BACKSPACE)
	check(plan.segment_count() == 0 and UiState.build_plan == plan, "One Backspace too many does nothing")
	plan.on_terrain_clicked(first_click)
	plan.on_terrain_clicked(second_click)
	preview = plan.get_node_or_null("RailConstructionPreview") as RailTrack3D
	if preview == null:
		return false
	check(preview.curve.point_count == 3 and is_equal_approx(plan.length(), drawn_length), "The same clicks draw the same track again")

	# The first Enter places the track: nothing is paid, the player can walk, and clicks change nothing any more.
	var accepted_curve: Curve3D = preview.curve
	_press_key(KEY_ENTER)
	check(plan.placed and not plan.wants_clicks() and UiState.current_diag == null and not UiState.movement_blocked
		and player.company.spending == 0, "The first Enter places the track without a dialog and without paying")
	plan.on_terrain_clicked(Vector3(40, 0, 23))
	_press_key(KEY_BACKSPACE)
	check(preview.curve == accepted_curve and accepted_curve.point_count == 3, "Clicks and Backspace leave a placed track alone")
	check(plan.caption() == "Track, 1000 mm · %s m · %s" % [DecimalStringHelper.fixed(accepted_curve.get_baked_length(), 1),
		DecimalStringHelper.money(2 * CompanyData.TRACK_SEGMENT_COST)], "The texts name gauge, length and price: %s" % plan.caption())

	# Esc goes back to drawing with everything still there.
	_press_key(KEY_ESCAPE)
	check(UiState.build_plan == plan and not plan.placed and plan.wants_clicks() and preview.curve == accepted_curve,
		"Esc takes back the placing, not the track")
	_press_key(KEY_ENTER)

	# Without enough money it stays placed, and no vegetation is cleared.
	player.company.cash = plan.price() - 1
	_press_key(KEY_ENTER)
	check(UiState.build_plan == plan and plan.placed and plan.details().begins_with("Insufficient funds")
		and services.rails.track_storage.get_all().size() == 1 and player.company.spending == 0
		and grass._rail_clearance.get_cell(Vector2i.ZERO) == null,
		"A track the company can't afford leaves cash, tracks and vegetation alone")
	player.company.cash = plan.price()
	_press_key(KEY_ENTER)
	_press_key(KEY_ENTER)
	await get_tree().process_frame
	check(player.company.cash == 0 and player.company.spending == 2 * CompanyData.TRACK_SEGMENT_COST,
		"The second Enter charges once for the full section")
	check(not is_instance_valid(preview) and UiState.build_plan == null and UiState.ui_mode == Enums.UiMode.WALKING,
		"Acceptance replaces the draft and exits build mode")

	# The approach was already planned before construction. Its next lookahead
	# can now enter the entire accepted section using the exact preview curve.
	var track: RailTrackData = RailTrackData.get_by_num(26)
	if track == null:
		return false
	var view: RailTrack3D = services.rails.track_storage.get_container_by_num(track.num)
	check(view != null and view.curve == accepted_curve and track.curve == accepted_curve
		and view.get_bed_mesh().collision_mode == PathMesh3D.COLLISION_MODE_TRIMESH,
		"The completed rail uses the accepted curve and solid ballast")
	active_path.ensure_lookahead(0.0)
	check(active_path.segments.size() == 2 and active_path.segments.back().track_num == track.num
		and active_path.segments.back().end_node == track.get_end_node(),
		"An existing approach route can find the full accepted section")
	check(VehiclePathSegmentBuilder.get_next_track_num_from_node(track.nodes[0]) == approach.num
		and services.rails.fork_storage.get_by_track(track.num) == track.nodes[0].fork,
		"The registered fork routes trains back to the approach")
	check(approach.curve == approach_curve and junction.handle_out == approach_curve.get_point_out(0),
		"Construction preserves the existing approach curve")
	active_path.free()

	# Test live emitter materials and CPU masks on both sides of the tile seam.
	# White pixels outside the track footprint retain the local vegetation.
	for layer: Grass in [grass, wheat]:
		var left: Image = layer._rail_clearance.get_cell(Vector2i.ZERO)
		var right: Image = layer._rail_clearance.get_cell(Vector2i(1, 0))
		check(left != null and right != null and left.get_pixel(31, 20).r == 0.0
			and right.get_pixel(0, 20).r == 0.0 and left.get_pixel(0, 0).r == 1.0,
			"Rail clears %s across the emitter seam and preserves nearby coverage" % layer.get_vegetation_layer())
		var material: ShaderMaterial = layer._tiles[Vector2i.ZERO].process_material
		check(material.get_shader_parameter("rail_clearance_enabled") == true,
			"Already active %s emitters receive the new mask" % layer.get_vegetation_layer())
		# Emitter recycling must remove the old tile's mask.
		layer._update_tiles(Vector2i(5, 5))
		check(layer._tiles[Vector2i(5, 5)].process_material == layer._process_material,
			"Recycled %s emitters use the coverage at their new location" % layer.get_vegetation_layer())
	# A second accepted branch must keep the live switch selection and allocate
	# an unused track ID. An abandoned plan consumes neither money nor an ID.
	plan = _begin_build(services, fork)
	plan.on_terrain_clicked(Vector3(24, 0, 5))
	_press_key(KEY_ESCAPE)
	await get_tree().process_frame
	check(not is_instance_valid(plan) and UiState.build_plan == null
		and services.rails.track_storage._max_num == track.num and player.company.cash == 0,
		"Escape discards the plan without allocating an ID or spending money")
	plan = _begin_build(services, fork)
	player.company.cash = CompanyData.TRACK_SEGMENT_COST
	plan.on_terrain_clicked(Vector3(24, 0, 5))
	var setting: CurrentJunctionSetting = fork.setting.current
	_press_key(KEY_ENTER)
	_press_key(KEY_ENTER)
	var second: RailTrackData = RailTrackData.get_by_num(27)
	check(second != null and fork.setting.current == setting and setting.connected == track.num
		and fork_view.fork_mesh.visible and player.company.cash == 0,
		"Adding a second branch preserves the live setting and exposes a switch")
	if second == null:
		return false
	fork.switch()
	check(VehiclePathSegmentBuilder.get_next_track_num_from_node(junction) == second.num,
		"Throwing the switch routes onto the second accepted branch")

	# The same height tolerance as the map baker should preserve grass below a
	# bridge span. This curve is well away from either of the new rail sections.
	var elevated := Curve3D.new()
	elevated.add_point(Vector3(65, 8, 65))
	elevated.add_point(Vector3(75, 8, 65))
	world.clear_rail_vegetation(elevated, 2.0)
	check(grass._rail_clearance.get_cell(Vector2i(4, 4)) == null
		and wheat._rail_clearance.get_cell(Vector2i(4, 4)) == null,
		"Elevated rail keeps the vegetation below it")

	# The fixture owns its services and resources. Break the node/track and
	# setting/fork references before freeing the test world.
	for built: RailTrackData in [track, second]:
		built.nodes[0].fork = null
		built.nodes.clear()
	junction.fork = null
	approach.nodes.clear()
	fork.setting.parent = null
	GlobalState.player = null
	GlobalState.world_container = null
	player.free()
	services.free()
	camera.free()
	return true


func _begin_build(services: WorldServicesCoordinator, fork: RailJunctionData) -> PlannedTrack:
	var plan: PlannedTrack = PlannedTrack.at(fork)
	services.rails.add_child(plan)
	return plan


func _press_key(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	get_viewport().push_input(event)
