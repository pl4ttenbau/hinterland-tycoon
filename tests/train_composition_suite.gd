extends RefCounted
## The TrainCompositionDialog: a click in the catalog adds a vehicle to the train shown from the side, the buttons in
## the heading move and remove the selected one, the catalog can show only locomotives or only wagons, long trains scroll, and the dialog fits small screens (GameDialog).
## Buying is covered by radial_actions_suite.gd.

var passed: int = 0
var failures: int = 0
var tree: SceneTree
var viewport: SubViewport
var dialog: TrainCompositionDialog

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	viewport = SubViewport.new()
	viewport.size = Vector2i(1280, 800)
	tree.root.add_child(viewport)
	for test: StringName in [&"test_train", &"test_catalog_clicks", &"test_catalog_filter", &"test_long_train", &"test_small_screens"]:
		dialog = (load("res://scenes/ui/dialogs/train_composition/train_composition_dialog.tscn") as PackedScene).instantiate()
		viewport.add_child(dialog)
		await tree.process_frame
		if await call(test) != true:
			check(false, "%s aborted" % test)
		dialog.free()
	viewport.free()
	print("Train composition tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

func _add(key: String) -> void:
	(dialog.get_node("%AddableVehiclesList") as VehicleListUi).selection_changed.emit(key)

func _press(button: String) -> void:
	(dialog.get_node(button) as Button).pressed.emit()

func _disabled(button: String) -> bool:
	return (dialog.get_node(button) as Button).disabled

## The vehicles as shown, front first.
func _shown() -> Array[TrainCompositionVehicle]:
	var vehicles: Array[TrainCompositionVehicle] = []
	for child: Node in dialog.get_node("%TrainVehicles").get_children():
		if child is TrainCompositionVehicle:
			vehicles.append(child)
	return vehicles

func _keys() -> Array[String]:
	var keys: Array[String] = []
	for vehicle: TrainCompositionVehicle in _shown():
		keys.append(vehicle.train_veh.veh_type_key)
	return keys

func test_train() -> bool:
	check(dialog.get_node("%EmptyNote").visible and _disabled("%OkButton") and _disabled("%RemoveVehicle"), "Empty: a note, nothing to buy or remove")
	for key: String in ["mpsb_12", "mpsb_wismar_wagon", "mpsb_open_wagon"]:
		_add(key)
	check(_keys() == (["mpsb_12", "mpsb_wismar_wagon", "mpsb_open_wagon"] as Array[String]), "Added to the end: %s" % [_keys()])
	check(not dialog.get_node("%EmptyNote").visible and not _disabled("%OkButton"), "The note is gone, the train can be bought")
	var shown: Array[TrainCompositionVehicle] = _shown()
	check(shown[0].get_node("%Pictures").get_child_count() == 2 and shown[1].get_node("%Pictures").get_child_count() == 1, "The locomotive brings its tender")
	check(shown[0].custom_minimum_size.x > 60.0 and shown[0].custom_minimum_size.y >= TrainCompositionVehicle.HEIGHT, "A vehicle is as large as its pictures: %s" % shown[0].custom_minimum_size)
	check(shown[2].button_pressed and _disabled("%MoveBack") and not _disabled("%MoveForward"), "The vehicle just added is selected, and is the last")

	_press("%MoveForward")
	check(_keys() == (["mpsb_12", "mpsb_open_wagon", "mpsb_wismar_wagon"] as Array[String]), "It moves forward: %s" % [_keys()])
	check(_shown()[1].button_pressed and not _disabled("%MoveBack"), "and stays selected")
	_press("%MoveBack")
	check(_keys()[2] == "mpsb_open_wagon", "and back")

	var first: TrainCompositionVehicle = _shown()[0]
	first.button_pressed = true
	first.pressed.emit()
	check(_disabled("%MoveForward") and not _shown()[2].button_pressed, "A click selects the locomotive instead")
	_press("%RemoveVehicle")
	check(_keys() == (["mpsb_wismar_wagon", "mpsb_open_wagon"] as Array[String]) and _shown()[0].button_pressed, "Removed; the next one is selected")
	_press("%RemoveVehicle")
	_press("%RemoveVehicle")
	check(_shown().is_empty() and dialog.get_node("%EmptyNote").visible and _disabled("%RemoveVehicle"), "Empty again")
	return true

## A left click adds, again and again; the mouse wheel only scrolls.
func test_catalog_clicks() -> bool:
	var item: VehicleListItemUi = dialog.get_node("%AddableVehiclesList").get_node("%ItemsContainer").get_child(0)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	item._gui_input(click)
	item._gui_input(click)
	check(_keys() == ([item.veh_type_key, item.veh_type_key] as Array[String]), "Two clicks, two vehicles: %s" % [_keys()])
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	item._gui_input(wheel)
	check(_shown().size() == 2, "The wheel adds nothing")
	return true

## The keys the catalog offers right now.
func _offered() -> Array[String]:
	var keys: Array[String] = []
	for item: VehicleListItemUi in dialog.get_node("%AddableVehiclesList").get_node("%ItemsContainer").get_children():
		keys.append(item.veh_type_key)
	return keys

## All, Locomotives and Wagons in the catalog's heading: together the last two are exactly the first.
func test_catalog_filter() -> bool:
	var all: Array[String] = _offered()
	var show_all: Button = dialog.get_node("%ShowAll")
	var show_locomotives: Button = dialog.get_node("%ShowLocomotives")
	check(show_all.button_pressed and all.has("mpsb_12") and all.has("mpsb_wismar_wagon"), "All vehicles at first")
	check(not all.has("mpsb_12_tender"), "but no tenders: they come with their locomotive")
	_add("mpsb_12")

	show_locomotives.button_pressed = true
	show_locomotives.pressed.emit()
	var locomotives: Array[String] = _offered()
	check(not show_all.button_pressed, "Only one filter at a time")
	check(locomotives.has("mpsb_12") and locomotives.has("wismar_railbus") and not locomotives.has("mpsb_wismar_wagon"), "Locomotives and railcars: %s" % [locomotives])
	_press("%ShowWagons")
	var wagons: Array[String] = _offered()
	check(wagons.has("mpsb_wismar_wagon") and not wagons.has("mpsb_12") and not wagons.has("mpsb_12_tender"), "Wagons, still without tenders: %s" % [wagons])
	check(locomotives.size() + wagons.size() == all.size(), "Every vehicle is one or the other")
	check(_keys() == (["mpsb_12"] as Array[String]), "The filter leaves the train alone")

	_press("%ShowAll")
	check(_offered() == all, "All again")
	return true

func test_long_train() -> bool:
	var panel: Control = dialog.get_node("Panel")
	var width: float = panel.size.x
	for count: int in range(12):
		_add("mpsb_wismar_wagon")
	for frame: int in range(4):
		await tree.process_frame
	var scroll: ScrollContainer = dialog.get_node("%TrainScroll")
	check(is_equal_approx(panel.size.x, width), "Twelve wagons don't widen the dialog: %.0f" % panel.size.x)
	check(scroll.scroll_horizontal > 0 and scroll.get_h_scroll_bar().max_value > scroll.size.x, "The train scrolls to the wagon just added: %d" % scroll.scroll_horizontal)
	return true

func test_small_screens() -> bool:
	var panel: Control = dialog.get_node("Panel")
	var buy: Control = dialog.get_node("%OkButton")
	var items: GridContainer = dialog.get_node("%AddableVehiclesList").get_node("%ItemsContainer")
	_add("mpsb_12")
	for screen: Vector2i in [Vector2i(1280, 800), Vector2i(1024, 600), Vector2i(800, 600), Vector2i(640, 600)]:
		viewport.size = screen
		for frame: int in range(4):
			await tree.process_frame
		var rect: Rect2 = panel.get_global_rect()
		check(rect.position.x >= 0.0 and rect.end.x <= screen.x and rect.position.y >= 0.0 and rect.end.y <= screen.y, "It fits %s: %s" % [screen, rect])
		check(rect.encloses(buy.get_global_rect()), "Buy train is inside at %s" % screen)
		check(rect.encloses((dialog.get_node("%ShowWagons") as Control).get_global_rect()), "The catalog's filter is inside at %s" % screen)
		check(items.columns == (2 if screen.x >= 1024 else 1), "Catalog columns at %s: %d" % [screen, items.columns])
	viewport.size = Vector2i(1280, 800)
	return true
