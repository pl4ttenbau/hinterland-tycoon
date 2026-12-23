@tool
## The shared sky and light of every map (assets/packed/environment/day_environment.tscn). It holds
## two lightings, each its own small scene, and keeps one of them:
##   EditorLighting (editor_lighting.tscn): the old neutral light, a plain procedural sky and a fixed
##     sun. Maps are edited in it: Sky3D's coloured sky and ambient light made the scene look less
##     neutral, and editing is easier in an even, neutral light (user 2026-12-20).
##   GameLighting (game_lighting.tscn): the Sky3D day and night (sun, moon, sky dome, clouds).
## In the game, EditorLighting is removed; in the editor (a map instancing this scene), GameLighting
## is removed. Only one may stay: Godot uses a single WorldEnvironment per world, the first one to
## enter the tree, and would show the wrong one. Removing them from an instanced scene in the editor
## changes nothing on disk: a map saves only its overrides, the instance brings both back on load.
## Opened on its own (day_environment.tscn as the edited scene), nothing is removed, as that would be
## saved; tune each lighting in its own scene instead.
##
## Why a script on the root: maps instance this scene, and an instanced scene hides its children, so
## Sky3D's own time settings (two levels down, in GameLighting/TimeOfDay) are out of reach in a map.
## The root exports what a map needs instead; today that is the time of day.
##
## Time: Sky3D can run its own clock, but the game has GameClock (pause, fast-forward), so Sky3D's
## clock stays off. In the game time_of_day is the time the sky shows: it follows the session's
## GameClock every frame, with the fraction of the minute, so the sun moves smoothly.
## Pause and fast-forward need no code here: they act on the clock.
##
## Place and date: the sun's path depends on where and when. The map's position comes from its
## mapinfo.json (the centre of its geographic box, via the parent WorldMapScene's map_key), so
## Sachalin gets a different sun than the Harz. The clock shows local solar time (time zone =
## longitude / 15): the sun is highest at 12:00 on every map, and the 07:00 start has the same
## morning light everywhere (user 2026-12-19). The date is fixed (no seasons yet): month and day.
##
## Fog: the saved Environment has no fog, so maps stay clear while editing. In the game, fog is
## switched on in a private copy of the Environment, leaving the shared resource unchanged. Its
## colour follows the sun: the saved fog colour by day, night_fog_color once the sun is well below
## the horizon, blended through dusk and dawn. A fixed light fog glowed white at night (user
## 2026-12-19, "a bit white"), but the glow also had a mystical touch, so night fog stays a light
## grey-blue rather than black.
class_name DayEnvironment extends Node3D

## The time of day the sky shows, in hours: 12.0 is noon, 20.5 is half past eight in the evening.
@export_range(0.0, 23.99, 0.25, "suffix:h") var time_of_day: float = 12.0:
	set(value):
		time_of_day = value
		_apply_time()

## The date the sun's path is computed for. Fixed for now: 15 September, late summer at harvest
## time, with nights of about eleven hours on the German and Polish maps. In June the sun would
## rise before four there, and a 07:00 start would already be broad day.
@export_range(1, 12) var month: int = 9:
	set(value):
		month = value
		_apply_place()
@export_range(1, 31) var day: int = 15:
	set(value):
		day = value
		_apply_place()

## Where the sun is computed for when the parent is no map or its mapinfo has no geographic box
## (e.g. the default terrain): the middle of the MPSB map, latitude and longitude in degrees.
const FALLBACK_LAT_LON := Vector2(53.89, 13.44)

## Fog colour at night, in the game. By day the fog keeps the colour saved in the Environment.
@export var night_fog_color: Color = Color(0.3, 0.34, 0.4):
	set(value):
		night_fog_color = value
		_apply_fog_color()

## Sun height (sine of its elevation) where the fog colour starts to turn to night_fog_color, and
## where it is fully night: from a low evening sun to about 6° below the horizon (civil dusk).
const FOG_DAY_SUN_HEIGHT: float = 0.15
const FOG_NIGHT_SUN_HEIGHT: float = -0.1

## The Sky3D node (GameLighting), or null where the editor lighting is used. Set in _ready().
var sky: Sky3D
## The fog colour saved in the Environment: the daytime colour (game only, set in _ready()).
var _day_fog_color: Color
## Whether this is the game's private Environment copy whose fog colour may change.
var _owns_environment: bool = false


func _ready() -> void:
	var editing_this_scene: bool = Engine.is_editor_hint() and get_tree().edited_scene_root == self
	if not editing_this_scene:
		_drop_child("GameLighting" if Engine.is_editor_hint() else "EditorLighting")
	sky = get_node_or_null("GameLighting") as Sky3D
	# Following the clock is for the game only.
	set_process(not Engine.is_editor_hint() and sky != null)
	if sky == null:
		if not Engine.is_editor_hint():
			push_error("DayEnvironment: no GameLighting (Sky3D) child, the sky stays as saved")
		return
	# Our clock rules, not Sky3D's: no time running on its own, in the editor or in the game.
	sky.editor_time_enabled = false
	sky.game_time_enabled = false
	_apply_place()
	_apply_time()
	if not Engine.is_editor_hint() and sky.environment != null:
		# A copy, so the fog never reaches the shared resource (or the scene file, if saved).
		# Sky3D's own environment setter hands the copy to its sky dome as well.
		var environment: Environment = sky.environment.duplicate() as Environment
		environment.fog_enabled = true
		sky.environment = environment
		_day_fog_color = environment.fog_light_color
		_owns_environment = true
		_apply_fog_color()


## Removes and frees the named child at once, not with queue_free(): until it leaves the tree its
## WorldEnvironment would stay the one Godot shows.
func _drop_child(child_name: String) -> void:
	var child: Node = get_node_or_null(child_name)
	if child != null:
		remove_child(child)
		child.free()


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


## The map's position (latitude, longitude in degrees) from the parent WorldMapScene's map_key,
## or FALLBACK_LAT_LON. get() rather than a typed cast: in the editor the map script is not a tool
## script, but its exported map_key is still there.
func map_lat_lon() -> Vector2:
	var map_key: Variant = get_parent().get("map_key") if get_parent() != null else null
	var center: Vector2 = MapData.geo_center(map_key) if map_key is String else Vector2(NAN, NAN)
	return center if center.is_finite() else FALLBACK_LAT_LON


## Hands position, time zone and date to Sky3D's TimeOfDay, then moves the sun for the new place.
func _apply_place() -> void:
	if sky == null or sky.tod == null or not is_inside_tree():
		return
	var lat_lon: Vector2 = map_lat_lon()
	sky.tod.latitude = deg_to_rad(lat_lon.x)
	sky.tod.longitude = deg_to_rad(lat_lon.y)
	# Local solar time: 15° of longitude per hour.
	sky.tod.utc = lat_lon.y / 15.0
	sky.tod.month = month
	sky.tod.day = day
	_apply_time()


## Hands time_of_day to Sky3D. Called from the setter too, which runs before _ready() while the
## scene loads: then the sky is not there yet, and _ready() applies it.
func _apply_time() -> void:
	if sky == null or not is_inside_tree():
		return
	sky.current_time = time_of_day
	_apply_fog_color()


## Blends the fog colour between day and night by the sun's height. Sky3D has just moved the sun
## (current_time above): the SunLight sits on a unit sphere around the origin, looking at it, so
## the y of its position is the sine of the sun's elevation. Only the game's own Environment copy
## is changed, never the shared resource the editor shows.
func _apply_fog_color() -> void:
	if not _owns_environment or sky == null or sky.sun == null or sky.environment == null:
		return
	var sun_height: float = sky.sun.transform.origin.y
	var daylight: float = smoothstep(FOG_NIGHT_SUN_HEIGHT, FOG_DAY_SUN_HEIGHT, sun_height)
	sky.environment.fog_light_color = night_fog_color.lerp(_day_fog_color, daylight)
