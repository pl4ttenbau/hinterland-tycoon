## Command-line launcher for the road commands: tools/roads/roads.sh <repair | junctions> --map <map_key> [...]
##
## Only a launcher, like rail_track_repair_cli.gd: a --script file is compiled before the project's
## autoloads exist, so it must not name classes that need them. The work is in the scripts below,
## loaded at runtime once the autoloads are up; usage and details are there.
extends SceneTree

const COMMANDS: Dictionary = {
	"repair": "res://addons/hinterland_tools/infr/road_repair_tool.gd",
	"junctions": "res://addons/hinterland_tools/infr/road_junction_report.gd",
}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var command: String = args[0] if not args.is_empty() else ""
	if not COMMANDS.has(command):
		printerr("Usage: tools/roads/roads.sh <%s> --map <map_key> [...]" % " | ".join(COMMANDS.keys()))
		quit(2)
		return
	var script: GDScript = load(COMMANDS[command])
	if script == null or not script.can_instantiate():
		printerr("Cannot load %s." % COMMANDS[command])
		quit(1)
		return
	var tool: RefCounted = script.new()
	quit(tool.run(args.slice(1)))
