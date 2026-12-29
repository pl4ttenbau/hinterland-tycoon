extends RefCounted
## HudCompass: the needle has to point north as seen from the player's camera. The picture itself
## cannot be judged headless; these checks cover the direction, which is easy to get mirrored.

var checks: int = 0
var failures: int = 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func run(tree: SceneTree) -> int:
	var hud: HudCompass = load("res://scenes/ui/ingame/hud_compass.tscn").instantiate()
	tree.root.add_child(hud)
	var compass: Node3D = hud.get_node("Viewport/Compass")
	# Where the player looks -> where the needle must point in the picture. In the compass's little
	# world -Z is up on the screen and +X is right.
	var cases: Array[Array] = [
		["north", Vector3.FORWARD, Vector3.FORWARD],
		["east", Vector3.RIGHT, Vector3.LEFT],
		["south", Vector3.BACK, Vector3.BACK],
		["west", Vector3.LEFT, Vector3.RIGHT],
	]
	for case: Array in cases:
		var level: Basis = Basis.looking_at(case[1])
		# 0 = level, then steeply down, straight down and up: pitch must not change the heading.
		for pitch: float in [0.0, -80.0, -90.0, 60.0]:
			var view: Basis = level * Basis(Vector3.RIGHT, deg_to_rad(pitch))
			hud.show_heading(HudCompass.heading_of(view))
			# The model's N lies towards its own -Z.
			var needle: Vector3 = compass.basis * Vector3.FORWARD
			check(needle.distance_to(case[2]) < 0.01,
				"Looking %s at pitch %d the needle points to %s, not %s" % [case[0], pitch, needle, case[2]])
	check(hud.texture is ViewportTexture, "The HUD shows the rendered compass")
	check(hud.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Clicks go through the compass into the world")
	check((hud.get_node("Viewport") as SubViewport).own_world_3d, "The compass has its own world, apart from the map")
	tree.root.remove_child(hud)
	hud.free()
	print("HUD compass: %d checks, %d failures" % [checks, failures])
	return 1 if failures else 0
