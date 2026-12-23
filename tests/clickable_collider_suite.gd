extends RefCounted
## ClickableCollider passes a click up to the nearest node with an on_click(), and the things in the world
## have one. What the dialogs show is tested elsewhere (residence_dialog, interchanges); boarding a
## vehicle and the survey sign are in radial_actions. Nothing here enters the scene tree.

var passed: int = 0
var failed: int = 0

## Something clickable that counts its clicks and answers with `result`.
class Target extends Node3D:
	var clicks: int = 0
	var result: bool = true

	func on_click() -> bool:
		clicks += 1
		return result

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error(message)

func run(_context: SceneTree) -> int:
	GameTypes.ensure_initialized()
	for test: Callable in [_test_owner, _test_scenes, _test_platform, _test_depots]:
		if test.call() != true:
			check(false, "%s aborted" % test.get_method())
	print("Clickable collider tests: %d passed, %d failures" % [passed, failed])
	return 0 if failed == 0 else 1


## The nearest owner gets the click, also through nodes in between, and its answer comes back.
func _test_owner() -> bool:
	var outer := Target.new()
	var inner := Target.new()
	var between := Node3D.new()
	var body := ClickableCollider.new()
	outer.add_child(inner)
	inner.add_child(between)
	between.add_child(body)
	var handler := BaseEntityClickHandler.new()

	check(handler.handle_click(body), "The click did something")
	check(inner.clicks == 1 and outer.clicks == 0, "Only the nearest owner is clicked: %d, %d" % [inner.clicks, outer.clicks])
	inner.result = false
	check(not handler.handle_click(body) and outer.clicks == 0, "An owner that refuses ends it there")
	check(handler.handle_click(outer), "A thing that is its own body is asked directly, like a road vehicle")

	between.remove_child(body)
	check(body.click_owner() == null and not handler.handle_click(body), "A body without an owner does nothing")
	check(not handler.handle_click(between), "Neither does something that takes no clicks")
	for node: Node in [body, handler, outer]:
		node.free()
	return true


## In the real scenes every clickable body finds the scene's root: the house, industry, depot,
## switch or bus stop.
func _test_scenes() -> bool:
	var paths: Array[String] = [RailDepot3D.SCENE_PATH, RoadDepot3D.SCENE_PATH, TramDepot3D.SCENE_PATH,
		RailJunction3D.SCENE_PATH, "res://scenes/subscenes/infr/station/bus_stop_3d.tscn"]
	for type: ResBldType in GameTypes.res_bld_type_store.get_all():
		paths.append(type.scene_path)
	for type: IndustryType in GameTypes.industry_types:
		if type.building != null and not paths.has(type.building.scene_path):
			paths.append(type.building.scene_path)
	for path: String in paths:
		var root: Node = (load(path) as PackedScene).instantiate()
		var bodies: Array[ClickableCollider] = []
		for body: Node in root.find_children("*", "StaticBody3D", true, false):
			if body is ClickableCollider:
				bodies.append(body)
		check(not bodies.is_empty(), "%s can be clicked" % path)
		for body: ClickableCollider in bodies:
			check(body.click_owner() == root, "%s: the click reaches the scene's root" % path)
		root.free()
	return true


## The passenger platform: the deck is solid and clickable, the shelter and the board on it are only
## clickable, so the player walks through them. All of it goes with a hidden building.
func _test_platform() -> bool:
	var station := Target.new()
	var platform: RailPlatform3D = RailStop3D.DEFAULT_BUILDING.instantiate()
	station.add_child(platform)
	var deck: ClickableCollider = platform.get_node("StationBody")
	var building: ClickableCollider = platform.get_node("BuildingClick")
	check(deck.collision_layer == CollisionLayers.WORLD, "The deck is solid")
	check(building.collision_layer == CollisionLayers.CLICK_TARGETS and building.collision_mask == 0,
		"The shelter and the board only catch clicks")
	check(deck.click() and building.click() and station.clicks == 2, "Both pass clicks to the station: %d" % station.clicks)
	platform.hide_building()
	for shape: CollisionShape3D in building.find_children("*", "CollisionShape3D"):
		check(shape.disabled, "A hidden building's %s can't be clicked" % shape.name)
	station.free()
	return true


## A click on a depot asks for its buy dialog.
func _test_depots() -> bool:
	var requests: Array = []
	var record := func(depot: Variant) -> void: requests.append(depot)
	var rail_data := RailDepotData.new()
	rail_data.num = 73
	var road_data := RoadDepotData.new()
	var tram_data := TramDepotData.new()
	var cases: Array[Array] = [
		[RailDepot3D.SCENE_PATH, rail_data, SignalBus.request_spawn_action, 73],
		[RoadDepot3D.SCENE_PATH, road_data, SignalBus.request_road_vehicle_spawn, road_data],
		[TramDepot3D.SCENE_PATH, tram_data, SignalBus.request_tram_vehicle_spawn, tram_data],
	]
	for case: Array in cases:
		var depot: Node = (load(case[0]) as PackedScene).instantiate()
		var request: Signal = case[2]
		requests.clear()
		request.connect(record)
		check(not depot.on_click() and requests.is_empty(), "%s: nothing without a depot" % case[0])
		depot.set("depot", case[1])
		check(depot.on_click() and requests == [case[3]], "%s asks for its buy dialog: %s" % [case[0], requests])
		request.disconnect(record)
		depot.free()
	return true
