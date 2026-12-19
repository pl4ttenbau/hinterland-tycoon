@tool
## The shared sky and light of every map (assets/packed/environment/day_environment.tscn): a Sky3D
## node (sun, moon, sky dome, clouds) plus LocalReflections.
##
## Why a script on the root: maps instance this scene, and an instanced scene hides its children, so
## Sky3D's own time settings (two levels down, in Sky3D/TimeOfDay) are out of reach in a map. The
## root exports what a map needs instead; today that is the time of day.
##
## Time: Sky3D can run its own clock, but the game has GameClock (pause, fast-forward), so Sky3D's
## clock stays off, in the editor and in the game. time_of_day is the time the sky shows: in the
## editor it is what the inspector says (the sky follows at once); in the game it follows the
## session's GameClock every frame, with the fraction of the minute, so the sun moves smoothly.
## Pause and fast-forward need no code here: they act on the clock.
##
## Fog: the saved Environment has no fog, so maps stay clear while editing. In the game, fog is
## switched on in a private copy of the Environment, leaving the shared resource unchanged.
class_name DayEnvironment extends Node3D

## The time of day the sky shows, in hours: 12.0 is noon, 20.5 is half past eight in the evening.
@export_range(0.0, 23.99, 0.25, "suffix:h") var time_of_day: float = 12.0:
	set(value):
		time_of_day = value
		_apply_time()

## The Sky3D node, found by name: it extends WorldEnvironment and makes its own children.
@onready var sky: Sky3D = get_node_or_null("Sky3D") as Sky3D


func _ready() -> void:
	if sky == null:
		push_error("DayEnvironment: no Sky3D child, the sky stays as saved")
		return
	# Our clock rules, not Sky3D's: no time running on its own, in the editor or in the game.
	sky.editor_time_enabled = false
	sky.game_time_enabled = false
	_apply_time()
	# Following the clock is for the game only; in the editor the inspector value stays.
	set_process(not Engine.is_editor_hint())
	if not Engine.is_editor_hint() and sky.environment != null:
		# A copy, so the fog never reaches the shared resource (or the scene file, if saved).
		# Sky3D's own environment setter hands the copy to its sky dome as well.
		var environment: Environment = sky.environment.duplicate() as Environment
		environment.fog_enabled = true
		sky.environment = environment


## Follows the game clock. Managers.clock appears when the world services start, which can be after
## this node is ready, so it is looked up every frame; until then the sky keeps time_of_day.
func _process(_delta: float) -> void:
	var clock: GameClock = Managers.clock
	if not is_instance_valid(clock):
		return
	var hours: float = clock.hours_of_day()
	# Paused, the clock stands still: no need to move the sun (and recompute the sky) again.
	if not is_equal_approx(hours, time_of_day):
		time_of_day = hours


## Hands time_of_day to Sky3D. Called from the setter too, which runs before _ready() while the
## scene loads: then the sky is not there yet, and _ready() applies the time instead.
func _apply_time() -> void:
	if sky == null or not is_inside_tree():
		return
	sky.current_time = time_of_day
