## Command-line launcher for the road junction report: tools/roads/junctions.sh --map <map_key> [...]
##
## Only a launcher, like rail_track_repair_cli.gd: a --script file is compiled before the project's
## autoloads exist, so it must not name classes that need them. The work is in road_junction_report.gd,
## loaded at runtime once the autoloads are up; usage and details are there.
extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var script: GDScript = load("res://addons/hinterland_tools/infr/road_junction_report.gd")
	if script == null or not script.can_instantiate():
		printerr("Cannot load road_junction_report.gd.")
		quit(1)
		return
	var report: RefCounted = script.new()
	quit(report.run(OS.get_cmdline_user_args()))
