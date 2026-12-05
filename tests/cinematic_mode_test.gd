extends SceneTree

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	_run.call_deferred()
	create_timer(30.0).timeout.connect(func(): quit(1))


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _press_k(echo: bool = false) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_K
	key.pressed = true
	key.echo = echo
	root.push_input(key)


func _run() -> void:
	var ui: Node = root.get_node("UiState")
	var bus: Node = root.get_node("SignalBus")
	root.size = Vector2i(1280, 720)
	var original_mask: int = root.canvas_cull_mask
	var key := InputEventKey.new()
	key.physical_keycode = KEY_O
	check(not key.is_action(&"pause_world") and not key.is_action(&"toggle_cinematic_mode"), "O is free for the future screenshot shortcut")
	key.physical_keycode = KEY_P
	check(key.is_action(&"pause_world"), "P controls world pause again")
	var events: Array[bool] = []
	bus.cinematic_mode_changed.connect(func(enabled: bool): events.append(enabled))
	var hud: Control = load("res://scenes/ui/ingame/ingame_overlay.tscn").instantiate()
	root.add_child(hud)
	var wheel: Control = hud.get_node("OuterRadialMenu")
	var crosshair: Control = hud.get_node("CenterContainer")
	_press_k()
	check(not ui.cinematic_mode, "K leaves the main menu visible")
	ui.in_main_menu = false
	_press_k()
	check(ui.cinematic_mode, "The configured K shortcut enables cinematic mode")
	check(root.canvas_cull_mask & crosshair.visibility_layer == 0, "HUD is culled")
	check(root.canvas_cull_mask & hud.visibility_layer != 0, "Wheel ancestor remains drawable")
	check(root.canvas_cull_mask & wheel.visibility_layer != 0, "Wheel remains drawable")
	var button := Button.new()
	button.position = Vector2(100, 100)
	button.size = Vector2(100, 50)
	crosshair.add_child(button)
	var clicks: Array[int] = []
	button.pressed.connect(func(): clicks.append(1))
	await process_frame
	var mouse := InputEventMouseButton.new()
	mouse.position = button.global_position + Vector2(10, 10)
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	root.push_input(mouse)
	mouse = mouse.duplicate()
	mouse.pressed = false
	root.push_input(mouse)
	check(clicks.is_empty(), "Culled HUD controls cannot intercept mouse clicks")
	mouse = InputEventMouseButton.new()
	mouse.position = Vector2(640, 360)
	mouse.button_index = MOUSE_BUTTON_RIGHT
	mouse.pressed = true
	root.push_input(mouse)
	check(wheel.get_node("RadialMenu").visible and ui.movement_blocked, "Right-click still opens the wheel in cinematic mode")
	await create_timer(0.3).timeout
	wheel.get_node("RadialMenu").close_menu()
	await create_timer(0.3).timeout
	check(not ui.movement_blocked and ui.cinematic_mode, "Closing the wheel releases movement without leaving cinematic mode")
	var monitor: Control = load("res://addons/monitor_overlay/monitor_overlay.gd").new()
	root.add_child(monitor)
	check(root.canvas_cull_mask & monitor.visibility_layer == 0, "FPS monitor created during cinematic mode is culled")
	var icon := Sprite2D.new()
	wheel.get_node("RadialMenu/ItemIcons").add_child(icon)
	check(root.canvas_cull_mask & icon.visibility_layer != 0, "Dynamically created wheel icons remain drawable")
	_press_k(true)
	check(ui.cinematic_mode and events == [true], "Key repeat does not flicker cinematic mode")
	# Ordinary UI updates must survive the toggle rather than restoring stale visible flags.
	crosshair.hide()
	_press_k()
	check(not ui.cinematic_mode and root.canvas_cull_mask == original_mask, "K restores the original canvas mask")
	check(not crosshair.visible, "A HUD element hidden during cinematic mode stays hidden")
	check(events == [true, false], "Changes are announced once through the shared signal bus")
	_press_k()
	var dialog: Control = load("res://scenes/ui/dialogs/game_menu/game_menu_dialog.tscn").instantiate()
	root.add_child(dialog)
	check(not ui.cinematic_mode, "Opening a modal reveals the UI before it captures input")
	_press_k()
	check(not ui.cinematic_mode, "K cannot hide an open modal")
	dialog.queue_free()
	await process_frame
	ui.in_main_menu = true
	hud.queue_free()
	monitor.queue_free()
	await process_frame
	print("Cinematic mode: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
