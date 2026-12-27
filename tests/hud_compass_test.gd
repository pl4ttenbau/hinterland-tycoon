extends SceneTree
## Runner only: the suite is loaded once the autoloads exist, like the other scene tests.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var script: GDScript = load("res://tests/hud_compass_suite.gd")
	if script == null or not script.can_instantiate():
		quit(1)
		return
	var suite: RefCounted = script.new()
	var result: Variant = suite.run(self)
	# An aborted suite returns null; it must not silently turn into a passing exit.
	quit(result if result is int else 1)
