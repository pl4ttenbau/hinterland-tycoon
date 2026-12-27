extends RefCounted
## The floating "+300 DM" texts where money is earned (economy plan 3d): IncomePopups placing, merging
## and leaving out popups, and IncomePopup3D rising, fading and freeing itself.

var failures: int = 0
var tree: SceneTree

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(scene_tree: SceneTree) -> int:
	tree = scene_tree
	GameTypes.ensure_initialized()
	for test: Callable in [test_text, test_place_and_merge, test_animation, test_signal_and_refusals, test_view_distance, test_notes]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Income popup tests: %d failures" % failures)
	return 1 if failures > 0 else 0

#region Fixture
## The popups node and a site at (10, 0, 5), both in the tree. Returns [popups, site].
func fixture() -> Array:
	var popups := IncomePopups.new()
	tree.root.add_child(popups)
	var site := Node3D.new()
	tree.root.add_child(site)
	site.global_position = Vector3(10, 0, 5)
	return [popups, site]

func free_all(nodes: Array) -> void:
	for node: Node in nodes:
		if is_instance_valid(node):
			node.free()
#endregion

func test_text() -> bool:
	check(IncomePopup3D.text_for(300.0) == "+300 DM", "Whole marks: %s" % IncomePopup3D.text_for(300.0))
	check(IncomePopup3D.text_for(1200.0) == "+1,200 DM", "Thousands are grouped: %s" % IncomePopup3D.text_for(1200.0))
	check(IncomePopup3D.text_for(62.5) == "+63 DM", "Fractions are rounded: %s" % IncomePopup3D.text_for(62.5))
	return true

## A payment shows above the site; another one there soon after joins it; a later one opens a new popup.
func test_place_and_merge() -> bool:
	var nodes: Array = fixture()
	var popups: IncomePopups = nodes[0]
	var site: Node3D = nodes[1]
	var first: IncomePopup3D = popups.show_income(300.0, site)
	check(first != null and first.text == "+300 DM", "A popup shows the payment")
	if first != null:
		check(first.global_position.is_equal_approx(Vector3(10, IncomePopups.DEFAULT_HEIGHT, 5)), "It starts above the site: %s" % first.global_position)
		check(first.billboard == BaseMaterial3D.BILLBOARD_ENABLED and first.no_depth_test, "It faces the camera and shows through roofs")
	var joined: IncomePopup3D = popups.show_income(200.0, site)
	check(joined == first and first != null and first.text == "+500 DM", "A payment soon after joins the open popup")
	if first != null:
		first.advance(0.01)
		check(first.scale.x > 1.0, "Joining makes the text swell: %.2f" % first.scale.x)
	if first != null:
		first.advance(IncomePopups.MERGE_SECONDS + 0.1)
	var later: IncomePopup3D = popups.show_income(100.0, site)
	check(later != null and later != first and later.text == "+100 DM", "A later payment opens a new popup")
	var other := Node3D.new()
	tree.root.add_child(other)
	var elsewhere: IncomePopup3D = popups.show_income(50.0, other)
	check(elsewhere != null and elsewhere != later, "Another place gets its own popup")
	check(popups.get_child_count() == 3, "Three popups are showing: %d" % popups.get_child_count())
	other.free()
	free_all(nodes)
	return true

## Rises easing out, stays opaque, then fades, and frees itself at the end of its life.
func test_animation() -> bool:
	var nodes: Array = fixture()
	var popup: IncomePopup3D = (nodes[0] as IncomePopups).show_income(300.0, nodes[1])
	if popup == null:
		check(false, "A popup to animate")
		free_all(nodes)
		return true
	var start: float = popup.position.y
	popup.advance(IncomePopup3D.LIFETIME * 0.25)
	var quarter: float = popup.position.y - start
	check(quarter > 0.0 and popup.modulate.a == 1.0, "Early on it rises and is fully visible")
	popup.advance(IncomePopup3D.LIFETIME * 0.5)
	var three_quarters: float = popup.position.y - start
	check(three_quarters > quarter and three_quarters - quarter < quarter * 2.0, "It rises slower towards the top")
	check(popup.modulate.a < 1.0 and popup.modulate.a > 0.0 and is_equal_approx(popup.outline_modulate.a, popup.modulate.a), "Later it fades, outline included")
	popup.advance(IncomePopup3D.LIFETIME)
	check(popup.is_queued_for_deletion(), "At the end of its life it frees itself")
	free_all(nodes)
	return true

## The signal from CompanyData reaches the popups; nothing shows for no money or a missing site.
func test_signal_and_refusals() -> bool:
	var nodes: Array = fixture()
	var popups: IncomePopups = nodes[0]
	SignalBus.income_earned.emit(250.0, nodes[1])
	check(popups.get_child_count() == 1, "SignalBus.income_earned shows a popup")
	check(IncomePopup3D.text_for(-1200.0) == "−1,200 DM" and IncomePopup3D.text_for(250.0) == "+250 DM", "Costs have a minus")
	check(popups.show_income(0.0, nodes[1]) == null and popups.show_income(-5.0, nodes[1]) == null, "No money, no popup")
	check(popups.show_income(100.0, null) == null, "No site, no popup")
	var detached := Node3D.new()
	check(popups.show_income(100.0, detached) == null, "A site outside the tree shows nothing")
	detached.free()
	free_all(nodes)
	return true

## Payments far from the camera aren't shown.
func test_view_distance() -> bool:
	var nodes: Array = fixture()
	var popups: IncomePopups = nodes[0]
	var camera := Camera3D.new()
	tree.root.add_child(camera)
	camera.current = true
	camera.global_position = Vector3(10, 0, 5 + IncomePopups.MAX_DISTANCE + 50.0)
	check(popups.show_income(300.0, nodes[1]) == null, "Too far from the camera: nothing shown")
	camera.global_position = Vector3(10, 10, 40)
	check(popups.show_income(300.0, nodes[1]) != null, "Close to the camera: shown")
	camera.free()
	free_all(nodes)
	return true

## Notes to the player (lines 6f "Open Doors"): same floating text, own colours, longer to read, no merging.
func test_notes() -> bool:
	var nodes: Array = fixture()
	var popups: IncomePopups = nodes[0]
	SignalBus.place_note.emit("0 off · 3 on", nodes[1], false)
	var note: PlaceNote3D = popups.get_child(0) as PlaceNote3D if popups.get_child_count() == 1 else null
	check(note != null and note.text == "0 off · 3 on", "SignalBus.place_note shows a note")
	if note == null:
		free_all(nodes)
		return false
	check(note.modulate == PlaceNote3D.INFO_COLOUR and note.lifetime == PlaceNote3D.NOTE_LIFETIME, "A plain note is light and stays longer")
	var refusal: PlaceNote3D = popups.show_note("Stop the vehicle first.", nodes[1], true)
	check(refusal != null and refusal != note and refusal.modulate == PlaceNote3D.REFUSAL_COLOUR,
		"A refusal gets its own note in the refusal colour; notes never merge")
	check(popups.show_note("", nodes[1]) == null and popups.show_note("x", null) == null, "No text or no site, no note")
	note.advance(IncomePopup3D.LIFETIME + 0.1)
	check(not note.is_queued_for_deletion(), "A note outlives a money popup")
	note.advance(PlaceNote3D.NOTE_LIFETIME)
	check(note.is_queued_for_deletion(), "and then goes")
	free_all(nodes)
	return true
