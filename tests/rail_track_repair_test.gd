extends SceneTree
## Runner only: the suite also uses RailForkGenerator, which reaches autoload-dependent classes. A --script file
## cannot name those at compile time, so the suite is loaded once the autoloads exist.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var script: GDScript = load("res://tests/rail_track_repair_suite.gd")
	if script == null or not script.can_instantiate():
		quit(1)
		return
	var suite: RefCounted = script.new()
	quit(suite.run(self))
