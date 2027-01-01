extends SceneTree
## Runner only: the suite uses classes that need the autoloads. A --script file
## cannot name those at compile time, so the suite is loaded once the autoloads exist.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var script: GDScript = load("res://tests/road_repair_suite.gd")
	if script == null or not script.can_instantiate():
		quit(1)
		return
	var suite: RefCounted = script.new()
	quit(suite.run(self))
