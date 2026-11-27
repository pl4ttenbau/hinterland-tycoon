extends SceneTree
## Runner only: the suite builds road and tram Resources, which reaches autoload-dependent classes that a --script
## file cannot name at compile time. The suite is loaded once the autoloads exist.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var script: GDScript = load("res://tests/tram_tracks_suite.gd")
	if script == null or not script.can_instantiate():
		quit(1)
		return
	var suite: RefCounted = script.new()
	quit(suite.run(self))
