extends RefCounted
## TransitLine and LineStore: numbering, names, lookups and stop users. Plain Resources, so no world
## or scene is needed.

var passed: int = 0
var failures: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(_scene_tree: SceneTree) -> int:
	for test: StringName in [&"test_create_and_numbers", &"test_names", &"test_lookups", &"test_stop_users", &"test_rename", &"test_colors"]:
		if call(test) != true:
			check(false, "%s aborted" % test)
	print("Line store tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

## A plan visiting the given stops.
func _plan(stop_nums: Array[int]) -> RoutePlan:
	var plan := RoutePlan.new()
	for num: int in stop_nums:
		var point := RoutePoint.new()
		point.kind = RoutePoint.Kind.STOP
		point.target_num = num
		plan.points.append(point)
	return plan

## Numbers count up from 1 and are never reused; signals report each change once.
func test_create_and_numbers() -> bool:
	var store := LineStore.new()
	var added: Array[TransitLine] = []
	var removed: Array[TransitLine] = []
	store.line_added.connect(func(line: TransitLine) -> void: added.append(line))
	store.line_removed.connect(func(line: TransitLine) -> void: removed.append(line))
	var first: TransitLine = store.create(EnumInfrDomain.ROAD)
	var second: TransitLine = store.create(EnumInfrDomain.TRAM, _plan([1, 2]), "  Ring  ")
	check(first.num == 1 and second.num == 2 and added == [first, second], "Lines are numbered from 1 and announced")
	check(first.plan != null and first.plan.points.is_empty(), "A line without a plan gets an empty one")
	check(second.plan.points.size() == 2 and second.mode == EnumInfrDomain.TRAM, "A given plan and mode are kept")
	check(second.line_name == "Ring", "Names are stored trimmed")
	check(store.remove(1) and removed == [first] and store.get_by_num(1) == null, "Removing a line drops and announces it")
	check(not store.remove(1) and removed.size() == 1, "Removing it twice does nothing")
	check(store.create(EnumInfrDomain.ROAD).num == 3, "A removed line's number is not handed out again")
	return true

func test_names() -> bool:
	var store := LineStore.new()
	var unnamed: TransitLine = store.create(EnumInfrDomain.ROAD)
	var ring: TransitLine = store.create(EnumInfrDomain.ROAD, null, "Ring")
	check(unnamed.display_name() == "Line 1" and ring.display_name() == "Ring", "Lines show their name, or 'Line <num>'")
	check(store.name_error("   ") != "", "An empty name is refused")
	check(store.name_error(" ring ") == "Ring already exists.", "Names are unique without case: %s" % store.name_error(" ring "))
	check(store.name_error("line 1") != "", "A default name counts as taken")
	check(store.name_error("Ring", ring.num) == "", "A line may keep its own name when renamed")
	check(store.name_error("Harbour") == "", "A new name is fine")
	return true

func test_lookups() -> bool:
	var store := LineStore.new()
	var bus: TransitLine = store.create(EnumInfrDomain.ROAD)
	var tram: TransitLine = store.create(EnumInfrDomain.TRAM)
	var bus_two: TransitLine = store.create(EnumInfrDomain.ROAD)
	check(store.get_all() == [bus, tram, bus_two] and store.size() == 3, "All lines in number order")
	check(store.of_mode(EnumInfrDomain.ROAD) == [bus, bus_two], "Lines filtered by vehicle kind")
	check(store.of_mode(EnumInfrDomain.TRAM) == [tram], "The tram line on its own")
	check(store.get_by_num(2) == tram, "A line by its number")
	return true

func test_stop_users() -> bool:
	var store := LineStore.new()
	var a: TransitLine = store.create(EnumInfrDomain.ROAD, _plan([4, 5]))
	var b: TransitLine = store.create(EnumInfrDomain.TRAM, _plan([5, 6]))
	check(store.users_of_stop(5) == [a, b] and store.users_of_stop(4) == [a], "Lines visiting a stop are found")
	check(store.users_of_stop(7).is_empty() and a.references_stop(4) and not a.references_stop(6), "Other stops have no users")
	return true

## rename() checks the name like name_error() and announces the change once.
func test_rename() -> bool:
	var store := LineStore.new()
	var ring: TransitLine = store.create(EnumInfrDomain.ROAD, null, "Ring")
	var harbour: TransitLine = store.create(EnumInfrDomain.ROAD, null, "Harbour")
	var changed: Array[TransitLine] = []
	store.line_changed.connect(func(line: TransitLine) -> void: changed.append(line))
	check(store.rename(ring.num, "  Old Town ") == "" and ring.line_name == "Old Town" and changed == [ring], "A free name is taken, trimmed, and announced")
	check(store.rename(harbour.num, "old town") != "" and harbour.line_name == "Harbour" and changed.size() == 1, "A taken name is refused and nothing changes")
	check(store.rename(ring.num, "") != "", "An empty name is refused")
	check(store.rename(99, "Nowhere") != "", "A missing line is refused")
	return true


## Relative luminance of an sRGB colour (WCAG), for contrast checks.
func _luminance(colour: Color) -> float:
	var linear: Color = colour.srgb_to_linear()
	return 0.2126 * linear.r + 0.7152 * linear.g + 0.0722 * linear.b

## Each new line gets its own generated colour: fixed per number, readable on the dark brown panels,
## and far from the colours of the lines just before it. Swatches are round and cached.
func test_colors() -> bool:
	var store := LineStore.new()
	var first: TransitLine = store.create(EnumInfrDomain.ROAD)
	var second: TransitLine = store.create(EnumInfrDomain.TRAM)
	check(first.color.is_equal_approx(LineColors.for_number(1)) and second.color.is_equal_approx(LineColors.for_number(2)),
		"A new line gets the colour of its number")
	check(LineColors.for_number(5).is_equal_approx(LineColors.for_number(5)), "The same number always gives the same colour")
	var panel := Color(0.18, 0.11, 0.09)
	for num: int in range(1, 25):
		var colour: Color = LineColors.for_number(num)
		var contrast: float = (_luminance(colour) + 0.05) / (_luminance(panel) + 0.05)
		check(contrast >= 4.5, "Line %d's colour reads on the dark panels: %.1f:1" % [num, contrast])
		check(colour.r >= 0.0 and colour.r <= 1.0 and colour.g >= 0.0 and colour.g <= 1.0 and colour.b >= 0.0 and colour.b <= 1.0,
			"Line %d's colour is a valid sRGB colour" % num)
		if num > 1:
			var previous: Color = LineColors.for_number(num - 1)
			var apart: float = Vector3(colour.r - previous.r, colour.g - previous.g, colour.b - previous.b).length()
			check(apart > 0.25, "Lines %d and %d look different: %.2f apart" % [num - 1, num, apart])
	var changed: Array = []
	store.line_changed.connect(func(line: TransitLine) -> void: changed.append(line))
	check(store.set_color(first.num, Color(0.2, 0.4, 0.9, 0.3)) and first.color == Color(0.2, 0.4, 0.9, 1.0),
		"The player can give a line another colour, always opaque")
	check(changed == [first], "Lists hear about the new colour")
	check(not store.set_color(99, Color.RED), "No such line, no colour")
	first.color = LineColors.for_number(1)
	var swatch: Texture2D = LineColors.swatch(first.color)
	check(swatch.get_width() == LineColors.SWATCH_SIZE and swatch == LineColors.swatch(first.color), "Swatches are small and cached")
	var image: Image = swatch.get_image()
	var middle: int = LineColors.SWATCH_SIZE >> 1
	var centre: Color = image.get_pixel(middle, middle)
	# 8-bit pixels: compare within one step.
	var close: bool = absf(centre.r - first.color.r) < 0.01 and absf(centre.g - first.color.g) < 0.01 \
		and absf(centre.b - first.color.b) < 0.01 and centre.a > 0.99
	check(close and image.get_pixel(0, 0).a == 0.0, "A swatch is a filled circle: %s in the middle" % centre)
	return true
