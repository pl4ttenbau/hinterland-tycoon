extends RefCounted
## The mouse look of the walking player (addons/Basic FPS Player). Until 2026-12-29 its smoothing went past the target
## when a frame took longer than 1/50 s, and below 25 fps farther each time: the view shook wildly by itself.

const PLAYER_SCENE: String = "res://scenes/subscenes/player.tscn"
## Angles smaller than this count as none, in radians: they can't be measured more exactly.
const NOTHING: float = 0.01

var passed: int = 0
var failures: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(_scene_tree: SceneTree) -> int:
	if test_settles() != true:
		check(false, "test_settles aborted")
	print("Player look tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

## After one move of the mouse the view comes to rest there at every frame rate, and never turns away from it again.
func test_settles() -> bool:
	for fps: int in [120, 60, 40, 24, 10, 3]:
		var player: PlayerAvatar = load(PLAYER_SCENE).instantiate()
		var body: BasicFpsPlayer = player.walking_body
		var head: Node3D = body.get_node("Head")
		body.set_rotation_target(Vector2(-60.0, -40.0))
		var side := Quaternion(Vector3.UP, body.rotation_target_player)
		var up := Quaternion(Vector3.RIGHT, body.rotation_target_head)
		var away: float = body.quaternion.angle_to(side) + head.quaternion.angle_to(up)
		check(away > 0.3, "The mouse asks for a turn: %.2f" % away)
		var calm: bool = true
		for frame: int in range(40):
			body.rotate_player(1.0 / fps)
			var now: float = body.quaternion.angle_to(side) + head.quaternion.angle_to(up)
			calm = calm and now <= away + NOTHING
			away = now
		check(calm, "At %d fps the view only turns towards where the mouse points" % fps)
		check(away < NOTHING, "At %d fps it comes to rest there: %.3f away" % [fps, away])
		player.free()
	return true
