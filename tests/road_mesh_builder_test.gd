extends SceneTree
## Runner only: the suite builds road meshes and Resources, which reach autoload-dependent classes that a --script
## file cannot name at compile time. The suite is loaded once the autoloads exist.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var script: GDScript = load("res://tests/road_mesh_builder_suite.gd")
	if script == null or not script.can_instantiate():
		quit(1)
		return
	var suite: RefCounted = script.new()
	var result: Variant = suite.run(self)
	# An aborted suite returns null; it must not silently turn into a passing exit.
	quit(result if result is int else 1)
