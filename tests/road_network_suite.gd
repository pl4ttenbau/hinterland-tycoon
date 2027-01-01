## Builds a small made-up town road by road, as a player would, and tears parts of it down again. After every step it checks
## how the roads are joined (RoadJoints, corner pieces, crossing patches, textures) and which road each house uses.
##
## Every result is checked twice: against what we expect by hand for this town, and against a reference that works everything
## out from scratch, as when loading a map. So the game may take any shortcut it likes when a road is built, e.g. only look at
## the surroundings, as long as the result is the same as without it.
##
## test_random_network does the same with a big random network and only the reference. The seed is fixed: a failure comes back.
## It also prints how many roads were drawn anew for each new road, and how long that took.
extends RefCounted

const SEED: int = 20270101
const LATTICE: int = 6
const LATTICE_SPACING: float = 80.0
const TYPES: Array[String] = ["rural_road", "cobblestone_road", "mud_road"]

var failures: int = 0
var checks: int = 0
var services: WorldServicesCoordinator
## The roads and houses of the made-up town by name.
var roads: Dictionary[String, RoadData] = {}
var houses: Dictionary[String, Residence3D] = {}
## Which road each house should use, by name; "" for none. Steps only name the houses that change.
var expected: Dictionary[String, String] = {}
## Of all steps measured since the last _print_costs(): roads drawn anew, roads there were, and microseconds.
var _redrawn: Array[int] = []
var _existing: Array[int] = []
var _times: Array[int] = []


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)


func run(tree: SceneTree) -> int:
	check(GameTypes.ensure_initialized() == OK, "Types initialize")
	services = load("res://scenes/subscenes/world_services.tscn").instantiate()
	tree.root.add_child(services)
	check(services.initialize() == OK, "Services initialize")
	services.world_timer.stop()
	services.passenger_timer.stop()
	services.roads.road_splitted.connect(_on_road_splitted)
	# Houses only look for roads once the map's roads are there. This map has none.
	services.town_buildings._on_roads_spawned()
	for test: String in ["test_town", "test_split", "test_split_between_points", "test_random_network"]:
		check(await call(test, tree) == true, test + " completed")
		_clear_map()
		await tree.process_frame
	services.free()
	print("Road network: %d checks, %d failures" % [checks, failures])
	return 1 if failures else 0


## Cutting a road makes a new one. The made-up town calls it "<name>_rest".
func _on_road_splitted(split: RoadSplit) -> void:
	var old_name: Variant = roads.find_key(split.first)
	if old_name != null:
		roads["%s_rest" % old_name] = split.second


#region The town
##                     bridge (6 m up)
##      (0,0)            |         (100,0)          (200,0)
##        +-- main_west -|------------+---------------+-- main_east --+ (400,-52) -- branch --
##        |                           |                               |
##     west_lane                  mid_lane                           link
##        |                           |                               |
##        +------ south_lane ---------+                             north
##
## (link and north really go up, to z = -252.) Far away from it: everything else.
func test_town(_tree: SceneTree) -> bool:
	_house("under_bridge", Vector3(50, 0, 10))
	_house("east", Vector3(352, 0, -30))
	_house("inside", Vector3(80, 0, 60))
	_house("west", Vector3(20, 0, 45))
	_house("outer_corner", Vector3(-10, 0, -10))
	_house("by_link", Vector3(390, 0, -100))
	_house("by_branch", Vector3(450, 0, -40))
	_house("on_hill", Vector3(1050, 0, 1040))
	_house("in_ring", Vector3(600, 0, 40))
	_house("cut_middle", Vector3(150, 0, -120))
	_house("cut_right", Vector3(250, 0, -120))
	_house("nowhere", Vector3(700, 0, 700))
	# The map grid's squares are 32 m wide. One house stands exactly on a border, the other has a whole square between itself
	# and its road: looking only at the square a house stands in, or at the ones around it, would not be enough.
	_house("on_border", Vector3(320, 0, -20))
	_house("two_squares_away", Vector3(150, 0, -84))
	# Too far from the main road itself, but it is turned round and its door is 14 m closer.
	_house("with_door", Vector3(150, 0, -57), Vector3(0, 0, -14))

	_build("main_west", "rural_road", [Vector3.ZERO, Vector3(100, 0, 0), Vector3(200, 0, 0)])
	_check_step("one road", 0, 0, {"under_bridge": "main_west", "west": "main_west", "outer_corner": "main_west", "with_door": "main_west"})

	_build("main_east", "rural_road", [Vector3(200, 0, 0), Vector3(300, 0, -26), Vector3(400, 0, -52)])
	_check_step("a gentle joint", 0, 0, {"east": "main_east", "by_link": "main_east", "on_border": "main_east"})
	check(roads.main_west.end_heading != Vector3.ZERO and roads.main_west.end_heading.is_equal_approx(-roads.main_east.start_heading),
		"The older road turns towards the new one at a gentle joint")

	# "outer_corner" is as far from both roads, at the corner itself. The older one wins.
	_build("west_lane", "cobblestone_road", [Vector3.ZERO, Vector3(0, 0, 100)])
	_check_step("a sharp corner", 1, 0, {"west": "west_lane"})
	check(roads.main_west.start_corner_trim > 0.0 and roads.west_lane.start_corner_trim > 0.0, "Both roads stop short of a sharp corner")

	_build("mid_lane", "mud_road", [Vector3(100, 0, 0), Vector3(100, 0, 90)])
	_check_step("a T in the middle of a road", 1, 1, {"inside": "mid_lane", "with_door": "main_west_rest"})
	check(roads.main_west.node_count() == 2 and roads.main_west_rest.node_count() == 2, "The main road is cut in two at the T")
	check(roads.mid_lane.start_corner_trim > 0.0, "The side road stops short of the T")

	_build("south_lane", "mud_road", [Vector3(0, 0, 100), Vector3(100, 0, 90)])
	_check_step("a road that closes a block", 3, 1, {})

	_build("hill", "mud_road", [Vector3(1000, 0, 1000), Vector3(1100, 8, 1000)])
	_check_step("a road far away", 3, 1, {"on_hill": "hill"})

	_build("north", "rural_road", [Vector3(400, 0, -252), Vector3(400, 0, -152)])
	_check_step("a second network", 3, 1, {})

	# The textures of both networks started on their own; now they have to fit together. "link" ends where "north" ends, so
	# the two are drawn in opposite directions.
	_build("link", "rural_road", [Vector3(400, 0, -52), Vector3(400, 0, -152)])
	_check_step("a road that joins two networks", 4, 1, {"by_link": "link"})
	check(roads.link.texture_reversed != roads.north.texture_reversed, "The texture runs through roads drawn towards each other")

	_build("branch", "cobblestone_road", [Vector3(400, 0, -52), Vector3(500, 0, -52)])
	_check_step("a third road at a corner", 3, 2, {"by_branch": "branch"})

	_build("bridge", "rural_road", [Vector3(50, 6, -40), Vector3(50, 6, 40)])
	_check_step("a bridge, joined to nothing", 3, 2, {"under_bridge": "bridge"})

	_build("ring", "mud_road", [Vector3(600, 0, 0), Vector3(640, 0, 40), Vector3(600, 0, 80), Vector3(560, 0, 40), Vector3(600, 0, 0)])
	_check_step("a road that ends where it starts", 3, 2, {"in_ring": "ring"})

	# Nothing fits round a hairpin: both roads just run to the point.
	_build("hairpin_out", "rural_road", [Vector3(1200, 0, 0), Vector3(1240, 0, 0)])
	_build("hairpin_back", "rural_road", [Vector3(1240, 0, 0), Vector3(1200, 0, 6)])
	_check_step("a hairpin", 3, 2, {})
	check(not roads.hairpin_out.has_headings() and not roads.hairpin_out.has_corner_trims(), "A hairpin keeps its seam")

	_build("avenue", "rural_road", [Vector3(1200, 0, 200), Vector3(1250, 0, 200), Vector3(1300, 0, 200)])
	_build("boulevard", "cobblestone_road", [Vector3(1250, 0, 150), Vector3(1250, 0, 200), Vector3(1250, 0, 250)])
	_check_step("two roads crossing in their middles", 3, 3, {})
	check(_can_drive("avenue", "boulevard"), "One can turn where two roads cross in their middles")

	_build("cut", "rural_road", [Vector3(0, 0, -130), Vector3(100, 0, -130), Vector3(200, 0, -130), Vector3(300, 0, -130)])
	_check_step("a long road", 3, 3, {"cut_middle": "cut", "cut_right": "cut", "two_squares_away": "cut"})
	_check_spread()

	check(_can_drive("south_lane", "branch") and _can_drive("north", "mid_lane"), "One can drive all through the town")
	check(not _can_drive("main_west", "hill") and not _can_drive("main_west", "bridge"), "but not to the hill or onto the bridge")

	# Now the other way round.
	var second_half: int = services.roads.storage.next_num()
	_erase("cut", 1)
	roads["cut_rest"] = services.roads.storage.find(second_half) as RoadData
	check(roads.cut_rest != null, "Erasing in the middle leaves two roads")
	if roads.cut_rest == null:
		return false
	_check_step("a gap in a road", 3, 3, {"cut_middle": "", "cut_right": "cut_rest", "two_squares_away": ""})

	_erase("main_east", 1)
	_check_step("a crossing that is a corner again", 4, 2, {"east": ""})

	_erase("west_lane", 0)
	check(services.roads.storage.find(roads.west_lane.num) == null, "A road without spans is gone")
	_check_step("a corner without its second road", 2, 2, {"west": "bridge"})
	check(roads.main_west.start_corner_trim == 0.0, "The road that is left reaches its end again")

	_erase("main_west_rest", 0)
	_check_step("a T that is a corner now", 3, 1, {"with_door": ""})
	check(not roads.main_west.has_headings() and not roads.main_east.has_headings(), "Nothing is left of the gentle joint")

	check(not _can_drive("main_west", "main_east") and _can_drive("link", "north"), "The gap cuts the town in two, the rest stays connected")
	# What was erased can be built again. The bridge is still closer to "west" than the new main road.
	_build("main_west_again", "rural_road", [Vector3(200, 0, 0), Vector3(100, 0, 0)])
	_check_step("the gap closed again", 2, 2, {"with_door": "main_west_again"})
	check(_can_drive("main_west", "main_east"), "The new road connects both halves")
	_print_costs("Town")
	return true


func _can_drive(from: String, to: String) -> bool:
	var network := RoadPathfinder.new()
	network.build(services.roads.storage.get_all())
	return not network.find_path(roads[from].nodes[0], roads[to].nodes[0]).is_empty()


## The town has to cover several squares of the map grid and several terrain tiles, roads and houses alike. Otherwise a mistake
## in looking only at the surroundings would never show.
func _check_spread() -> void:
	# Any search enters the roads into the grid.
	services.roads.storage.near(Vector3.ZERO, 1.0)
	var grid: InfrLineGridStore = services.roads.storage._grid
	check(grid.cell_size == InfrLineGridStore.DEFAULT_CELL_SIZE, "The grid has its normal squares")
	for size: float in [grid.cell_size, grid.cell_size * InfrLineGridStore.PARTS_PER_TILE]:
		var road_squares: Dictionary[Vector2i, bool] = {}
		for road: RoadData in services.roads.storage.get_all():
			for point: Vector3 in road.curve.get_baked_points():
				road_squares[_square(point, size)] = true
		var house_squares: Dictionary[Vector2i, bool] = {}
		var apart: int = 0
		for house_name: String in houses:
			var exit: Vector3 = ResidenceRoadConnector.exit_for(houses[house_name])
			var connection: RoadConnection = houses[house_name].res_bld_obj.road_connection
			# Only houses with a road count: the others say nothing about finding one.
			if connection == null:
				continue
			house_squares[_square(exit, size)] = true
			var road: RoadData = services.roads.storage.find(connection.road_num) as RoadData
			if road != null and _square(road.curve.sample_baked(connection.dist_from_zero), size) != _square(exit, size):
				apart += 1
		check(road_squares.size() >= 4, "Roads lie in at least 4 squares of %d m: %d" % [size, road_squares.size()])
		check(house_squares.size() >= 2, "Houses stand in at least 2 squares of %d m: %d" % [size, house_squares.size()])
		check(apart >= 1, "Some houses reach a road in another square of %d m: %d" % [size, apart])


func _square(point: Vector3, size: float) -> Vector2i:
	return Vector2i((Vector2(point.x, point.z) / size).floor())


## Checks everything after one step. `changes` are the houses that use another road than before.
func _check_step(step: String, corners: int, crossings: int, changes: Dictionary) -> void:
	expected.merge(changes, true)
	for house_name: String in houses:
		var connection: RoadConnection = houses[house_name].res_bld_obj.road_connection
		var wanted: String = expected.get(house_name, "")
		var wanted_num: int = roads[wanted].num if not wanted.is_empty() else -1
		var found_num: int = connection.road_num if connection != null else -1
		check(found_num == wanted_num, "After %s, house \"%s\" uses \"%s\" (road %d, found %d)" % [step, house_name, wanted, wanted_num, found_num])
	check(services.roads.get_corner_views().size() == corners, "After %s there are %d corner pieces, found %d" % [step, corners, services.roads.get_corner_views().size()])
	check(services.roads.get_crossing_views().size() == crossings, "After %s there are %d crossings, found %d" % [step, crossings, services.roads.get_crossing_views().size()])
	_check_houses(step)
	_check_joints(step)
	_check_textures(step)
	_check_views(step)
#endregion


#region Splitting
## A bent road over a hill, cut where another road joins in the middle. Nothing but the new turning may look different.
func test_split(_tree: SceneTree) -> bool:
	_build("lane", "mud_road", [Vector3(2000, 0, 0), Vector3(2060, 3, 20), Vector3(2100, 5, 90), Vector3(2180, 1, 100), Vector3(2240, 0, 40)])
	_build("before", "rural_road", [Vector3(1950, 0, 0), Vector3(2000, 0, 0)])
	_build("after", "rural_road", [Vector3(2240, 0, 40), Vector3(2300, 0, 40)])
	var lane: RoadData = roads.lane
	var shape: Array[Vector3] = []
	for tenth: int in 21:
		shape.append(lane.position_at(lane.length() * tenth / 20.0))
	var length: float = lane.length()
	var old_num: int = lane.num
	var cut: float = lane.node_offset(2)
	var splits: Array[RoadSplit] = []
	var revisions: Array[int] = []
	var revision: int = services.roads.network_revision
	var note := func(split: RoadSplit) -> void:
		splits.append(split)
		revisions.append(services.roads.network_revision)
	services.roads.road_splitted.connect(note)
	_build("side", "rural_road", [Vector3(2100, 5, 90), Vector3(2080, 4, 160)])
	services.roads.road_splitted.disconnect(note)

	check(splits.size() == 1 and revisions == [revision] and services.roads.network_revision == revision + 1,
		"The cut is announced once, before the network change")
	if splits.size() != 1:
		return false
	var split: RoadSplit = splits[0]
	check(split.first == lane and lane.num == old_num and lane.node_count() == 3, "The first part is still the same road")
	check(split.second.num != old_num and split.second.node_count() == 3 and split.second.infr_type_key == "mud_road", "The rest is a new road of the same kind")
	check(absf(split.cut - cut) < 0.3 and absf(split.first.length() + split.second.length() - length) < 0.1, "No metre is lost")
	var furthest: float = 0.0
	for tenth: int in 21:
		var place: float = length * tenth / 20.0
		furthest = maxf(furthest, split.road_at(place).position_at(split.distance_on(place)).distance_to(shape[tenth]))
	check(furthest < 0.15, "Every place on the road is still where it was, at most %.2f m off" % furthest)
	check(_can_drive("before", "after") and _can_drive("side", "before") and _can_drive("side", "after"), "One can drive through and turn off both ways")
	check(split.first.nodes.back().cross != null and split.second.nodes.front().cross != null and roads.side.nodes.front().cross != null,
		"Three road ends meet at the cut, each linked")
	_check_joints("a cut")
	_check_textures("a cut")
	_check_views("a cut")

	# The far end's neighbour named the old road; erasing must find the new one there.
	check(services.roads.erase_segment(split.second, 1) == OK, "The new part can be erased like any road")
	check(not _can_drive("side", "after") and roads.after.nodes[0].cross == null, "and then nothing leads on")

	check(RoadSplitter.split(services.roads, roads.side, 0) == null, "A road can't be cut at its end")
	return true


## Cut where the road has no point, in each of its parts. Both of its ends were turned towards a neighbour: near them it may
## move a little, since that turn is worked out anew. Between its inner points it must not move at all.
func test_split_between_points(_tree: SceneTree) -> bool:
	for segment: int in 4:
		var z: float = 1000.0 + segment * 400.0
		var at := Vector3(2000, 0, z)
		var lane_name: String = "lane_%d" % segment
		_build(lane_name, "mud_road", [at, at + Vector3(60, 3, 20), at + Vector3(100, 5, 90), at + Vector3(180, 1, 100), at + Vector3(240, 0, 40)])
		_build("before_%d" % segment, "rural_road", [at + Vector3(-50, 0, 0), at])
		_build("after_%d" % segment, "rural_road", [at + Vector3(240, 0, 40), at + Vector3(300, 0, 10)])
		var lane: RoadData = roads[lane_name]
		check(lane.start_heading != Vector3.ZERO and lane.end_heading != Vector3.ZERO, "Both ends are turned towards a neighbour")
		var length: float = lane.length()
		var shape: Array[Vector3] = []
		for step: int in 101:
			shape.append(lane.position_at(length * step / 100.0))
		var cut: float = lerpf(lane.node_offset(segment), lane.node_offset(segment + 1), 0.4)
		var place: Vector3 = lane.position_at(cut)
		_build("side_%d" % segment, "rural_road", [place, place + Vector3(10, 0, -60)])

		var rest: RoadData = roads.get(lane_name + "_rest")
		check(rest != null and lane.node_count() == segment + 2 and rest.node_count() == 5 - segment, "Part %d: cut between two points" % segment)
		if rest == null:
			return false
		check(lane.last_node().position == place and rest.first_node().position == place, "Part %d: both halves end exactly there" % segment)
		var furthest: float = 0.0
		for point: Vector3 in shape:
			furthest = maxf(furthest, minf(lane.ensure_curve().get_closest_point(point).distance_to(point),
				rest.ensure_curve().get_closest_point(point).distance_to(point)))
		var allowed: float = 0.35 if segment in [0, 3] else 0.05
		check(furthest < allowed, "Part %d: the road keeps its shape, at most %.3f m off" % [segment, furthest])
		print("Cut in part %d: the road moved by %.3f m at most" % [segment, furthest])
		check(_can_drive("before_%d" % segment, "after_%d" % segment) and _can_drive("side_%d" % segment, "before_%d" % segment)
			and _can_drive("side_%d" % segment, "after_%d" % segment), "Part %d: one can drive through and turn off" % segment)
		_check_joints(lane_name)
	_check_textures("cuts between points")
	_check_views("cuts between points")
	return true
#endregion


#region Random network
## Roads between neighbouring points of a shaken-up grid, in random order, direction and type, every fifth step one is erased.
func test_random_network(_tree: SceneTree) -> bool:
	var random := RandomNumberGenerator.new()
	random.seed = SEED
	var points: Dictionary[Vector2i, Vector3] = {}
	for x: int in LATTICE:
		for z: int in LATTICE:
			points[Vector2i(x, z)] = Vector3(3000.0 + x * LATTICE_SPACING + random.randf_range(-12, 12), random.randf_range(0, 3),
				z * LATTICE_SPACING + random.randf_range(-12, 12))
	var gaps: Array[Array] = []
	for from: Vector2i in points:
		for to: Vector2i in [from + Vector2i.RIGHT, from + Vector2i.DOWN]:
			if points.has(to):
				gaps.append([points[from], points[to]] if random.randf() < 0.5 else [points[to], points[from]])
	for index: int in 120:
		_house("random_%d" % index, Vector3(3000.0 + random.randf_range(-60, 460), random.randf_range(0, 3), random.randf_range(-60, 460)))

	for step: int in range(1, 51):
		if step % 5 == 0:
			var all: Array[RoadData] = services.roads.storage.get_all()
			var erased: RoadData = all[random.randi_range(0, all.size() - 1)]
			var error: Error = _measured(func() -> Error: return services.roads.erase_span(erased, 0, erased.node_count() - 1))
			check(error == OK, "Random step %d erases a road" % step)
		else:
			var gap: Array = gaps.pop_at(random.randi_range(0, gaps.size() - 1))
			var from: Vector3 = gap[0]
			var to: Vector3 = gap[1]
			var middle: Vector3 = (from + to) / 2.0 + Vector3(random.randf_range(-6, 6), 0, random.randf_range(-6, 6))
			_build("random_%d" % step, TYPES[random.randi_range(0, TYPES.size() - 1)], [from, middle, to])
		var label: String = "random step %d" % step
		_check_houses(label)
		_check_joints(label)
		_check_textures(label)
		if step % 10 == 0:
			_check_views(label)
	check(services.roads.get_crossing_views().size() > 5, "The random network has enough crossings to mean something")
	_print_costs("Random network")
	return true
#endregion


#region Reference: everything from scratch
## Each house against every single road, without leaving any out beforehand. Compares distances, since two roads can be equally near.
func _check_houses(step: String) -> void:
	var wrong: PackedStringArray = []
	for house_name: String in houses:
		var exit: Vector3 = ResidenceRoadConnector.exit_for(houses[house_name])
		var nearest: float = INF
		for road: RoadData in services.roads.storage.get_all():
			nearest = minf(nearest, road.curve.get_closest_point(exit).distance_to(exit))
		var connection: RoadConnection = houses[house_name].res_bld_obj.road_connection
		if connection == null:
			if nearest <= ResidenceRoadConnector.MAX_DISTANCE:
				wrong.append("%s has no road, one is %.2f m away" % [house_name, nearest])
			continue
		var used: RoadData = services.roads.storage.find(connection.road_num) as RoadData
		if used == null:
			wrong.append("%s uses road %d, which is gone" % [house_name, connection.road_num])
			continue
		var distance: float = used.curve.sample_baked(connection.dist_from_zero).distance_to(exit)
		if absf(distance - nearest) > 0.05 or nearest > ResidenceRoadConnector.MAX_DISTANCE:
			wrong.append("%s reaches road %d in %.2f m, the nearest is %.2f m away" % [house_name, used.num, distance, nearest])
	check(wrong.is_empty(), "After %s, every house uses its nearest road: %s" % [step, "; ".join(wrong)])


## The roads' ends and shapes against fresh copies joined in one go, as when a map is loaded.
func _check_joints(step: String) -> void:
	var live: Array[RoadData] = services.roads.storage.get_all()
	var fresh: Array[RoadData] = []
	for road: RoadData in live:
		var copy := RoadData.of(road.num, road.infr_type_key)
		for node: RoadNode in road.nodes:
			var fresh_node: RoadNode = RoadNode.of(node.index, node.position, copy)
			fresh_node.handle_in = node.handle_in
			fresh_node.handle_out = node.handle_out
			copy.add_node(fresh_node)
		copy.build_curve()
		fresh.append(copy)
	RoadJoints.align(fresh)
	var wrong: PackedStringArray = []
	for index: int in live.size():
		var difference: String = _difference(live[index], fresh[index])
		if not difference.is_empty():
			wrong.append("road %d: %s" % [live[index].num, difference])
	# Nodes and road refer to each other, which would keep both alive for good.
	for copy: RoadData in fresh:
		copy.nodes.clear()
	check(wrong.is_empty(), "After %s, all roads are joined as if loaded like this: %s" % [step, "; ".join(wrong)])


func _difference(road: RoadData, wanted: RoadData) -> String:
	if road.start_heading.distance_to(wanted.start_heading) > 0.01 or road.end_heading.distance_to(wanted.end_heading) > 0.01:
		return "heads %s / %s instead of %s / %s" % [road.start_heading, road.end_heading, wanted.start_heading, wanted.end_heading]
	if absf(road.start_corner_trim - wanted.start_corner_trim) > 0.01 or absf(road.end_corner_trim - wanted.end_corner_trim) > 0.01:
		return "stops %.2f / %.2f m short instead of %.2f / %.2f m" % [road.start_corner_trim, road.end_corner_trim,
			wanted.start_corner_trim, wanted.end_corner_trim]
	if absf(road.length() - wanted.length()) > 0.02:
		return "is %.2f m long instead of %.2f m" % [road.length(), wanted.length()]
	for tenth: int in 11:
		var share: float = tenth / 10.0
		if road.position_at(road.length() * share).distance_to(wanted.position_at(wanted.length() * share)) > 0.05:
			return "runs elsewhere at %d %%" % (tenth * 10)
	return ""


## The texture has to run on from road to road at every joint. Where a chain of roads closes to a circle, one jump is allowed.
## Not compared with fresh copies: where a chain starts counting doesn't matter, as long as its roads agree.
func _check_textures(step: String) -> void:
	var jumps: PackedStringArray = []
	var allowed: int = 0
	# Which chain each road belongs to, to notice when one closes.
	var chains: Dictionary[RoadData, int] = {}
	for road: RoadData in services.roads.storage.get_all():
		chains[road] = road.num
	for meeting: RoadMeeting in RoadMeeting.find_all(services.roads.storage.get_all()):
		if meeting.kind() != RoadMeeting.Kind.JOINT or meeting.ends[0].road == meeting.ends[1].road:
			continue
		var from: RoadEnd = meeting.ends[0]
		var into: RoadEnd = meeting.ends[1]
		if chains[from.road] == chains[into.road]:
			allowed += 1
		var joined: int = chains[into.road]
		for road: RoadData in chains:
			if chains[road] == joined:
				chains[road] = chains[from.road]
		var corner: RoadCorner = RoadCorner.between(from, into)
		var gap: float = corner.curve_from(from).get_baked_length() if corner != null else 0.0
		var arriving: float = from.road.texture_at(from.stop_distance()) + from.texture_rate() * gap
		var going_on: float = into.road.texture_at(into.stop_distance())
		# texture_rate() counts going out of a road; into the second road it is the other way round.
		if absf(arriving - going_on) > 0.05 or from.texture_rate() != -into.texture_rate():
			jumps.append("%s at %.2f m, %s at %.2f m" % [from, arriving, into, going_on])
	check(jumps.size() <= allowed, "After %s, textures run on at all joints (%d closed circles): %s" % [step, allowed, "; ".join(jumps)])


## What is shown against freshly made meshes: a road whose ends or texture changed must have been drawn anew.
func _check_views(step: String) -> void:
	var outdated: PackedStringArray = []
	var all: Array[RoadData] = services.roads.storage.get_all()
	for road: RoadData in all:
		var view: RoadWay3D = services.roads.storage.find_container(road.num)
		if view == null or view.curve != road.curve or not _same_mesh(view.get_road_mesh().mesh, RoadMeshBuilder.for_road(road)):
			outdated.append(str(road))
	check(outdated.is_empty(), "After %s, every road is drawn as it is now: %s" % [step, ", ".join(outdated)])
	check(services.roads.storage.get_containers().size() == all.size(), "After %s there is one view per road" % step)

	var wanted: Array[AABB] = []
	for corner: RoadCorner in RoadJoints.corners(all):
		var view: RoadCorner3D = RoadCorner3D.of(corner, services.roads.storage.find_container(corner.first.road.num))
		wanted.append(_box(view.get_corner_mesh()))
		view.free()
	var shown: Array[AABB] = []
	for view: RoadCorner3D in services.roads.get_corner_views():
		shown.append(_box(view.get_corner_mesh()))
	check(_same_boxes(shown, wanted), "After %s, the corner pieces lie where they belong: %s instead of %s" % [step, shown, wanted])

	wanted.clear()
	for crossing: RoadCrossing in RoadJoints.crossings(all):
		var view: RoadCrossing3D = RoadCrossing3D.of(crossing, services.roads.storage.find_container(crossing.widest_road().num))
		wanted.append(_box(view.get_patch_mesh()))
		view.free()
	shown.clear()
	for view: RoadCrossing3D in services.roads.get_crossing_views():
		shown.append(_box(view.get_patch_mesh()))
	check(_same_boxes(shown, wanted), "After %s, the crossings lie where they belong: %s instead of %s" % [step, shown, wanted])


func _same_mesh(shown: Mesh, wanted: Mesh) -> bool:
	if shown == null or shown.get_surface_count() != wanted.get_surface_count():
		return false
	for surface: int in wanted.get_surface_count():
		var ours: Array = shown.surface_get_arrays(surface)
		var theirs: Array = wanted.surface_get_arrays(surface)
		if ours[Mesh.ARRAY_VERTEX] != theirs[Mesh.ARRAY_VERTEX] or ours[Mesh.ARRAY_TEX_UV] != theirs[Mesh.ARRAY_TEX_UV]:
			return false
	return true


func _box(instance: MeshInstance3D) -> AABB:
	return instance.mesh.get_aabb() if instance.mesh != null else AABB()


## The same boxes in any order.
func _same_boxes(shown: Array[AABB], wanted: Array[AABB]) -> bool:
	var left: Array[AABB] = shown.duplicate()
	for box: AABB in wanted:
		var match_index: int = left.find_custom(func(other: AABB) -> bool:
			return other.position.distance_to(box.position) < 0.05 and other.end.distance_to(box.end) < 0.05)
		if match_index < 0:
			return false
		left.remove_at(match_index)
	return left.is_empty()
#endregion


#region Building
func _build(road_name: String, type: String, points: Array[Vector3]) -> void:
	var road := RoadData.of(-1, type)
	for point: Vector3 in points:
		road.add_node(RoadNode.of(road.node_count(), point, road))
	road.build_curve()
	roads[road_name] = road
	_measured(func() -> Error:
		services.roads.build_road(road)
		return OK)


func _erase(road_name: String, segment: int) -> void:
	var error: Error = _measured(func() -> Error: return services.roads.erase_segment(roads[road_name], segment))
	check(error == OK, "A span of \"%s\" can be erased (%s)" % [road_name, error_string(error)])


## Runs one change of the network and notes what it cost: the time, and how many of the roads there before were drawn anew.
func _measured(change: Callable) -> Error:
	var before: Array[RoadData] = services.roads.storage.get_all().duplicate()
	# A Dictionary, because a function inside a function can't change the outer one's numbers.
	var redrawn: Dictionary[RoadData, bool] = {}
	var notes: Array[Callable] = []
	for road: RoadData in before:
		var note := func(_curve: Curve3D) -> void: redrawn[road] = true
		notes.append(note)
		road.curve_built.connect(note)
	var start: int = Time.get_ticks_usec()
	var error: Error = change.call()
	_times.append(Time.get_ticks_usec() - start)
	for index: int in before.size():
		before[index].curve_built.disconnect(notes[index])
	_redrawn.append(redrawn.size())
	_existing.append(before.size())
	return error


func _print_costs(title: String) -> void:
	var total: int = 0
	for time: int in _times:
		total += time
	print("%s, last step: %d of %d roads drawn anew. Steps took %.1f ms on average, %.1f ms at most." % [title, _redrawn.back(),
		_existing.back(), total / 1000.0 / _times.size(), _times.max() / 1000.0])
	print("%s, roads drawn anew per step: %s" % [title, _redrawn])
	_redrawn.clear()
	_existing.clear()
	_times.clear()


## A house at `position`. With `door` it is turned round and has a door there, seen from the house.
func _house(house_name: String, position: Vector3, door: Vector3 = Vector3.ZERO) -> void:
	var house := Residence3D.new()
	house.res_bld_obj = ResidenceBuildingData.new(-1, null)
	services.add_child(house)
	house.position = position
	if door != Vector3.ZERO:
		house.rotation.y = PI
		var marker := ResidenceDoor.new()
		house.add_child(marker)
		marker.position = door
	services.town_buildings.placed_buildings.append(house)
	houses[house_name] = house


func _clear_map() -> void:
	for house: Residence3D in houses.values():
		services.town_buildings.placed_buildings.erase(house)
		GlobalState.res_blds.erase(house.res_bld_obj)
		house.free()
	houses.clear()
	expected.clear()
	roads.clear()
	for road: RoadData in services.roads.storage.get_all().duplicate():
		check(services.roads.erase_span(road, 0, road.node_count() - 1) == OK, "%s can be cleared away" % road)
	check(services.roads.get_corner_views().is_empty() and services.roads.get_crossing_views().is_empty(), "An empty map has no corners or crossings left")
#endregion
