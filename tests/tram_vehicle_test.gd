extends SceneTree
## Runner only: the suite reaches autoload-dependent classes (GameTypes, VehicleData) that a --script
## file cannot name at compile time. The suite is loaded once the autoloads exist.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var script: GDScript = load("res://tests/tram_vehicle_suite.gd")
	if script == null or not script.can_instantiate():
		quit(1)
		return
	var suite: RefCounted = script.new()
	quit(suite.run(self))
