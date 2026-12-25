## The game's own clock (economy plan step 1): days and time of day in the game world, shown in the
## HUD as "Day 1, 12:02" (24-hour format).
##
## Why a clock of its own: vehicles drive at real speed, but an economy needs days (and later months)
## to book running costs and profits. So the calendar runs faster than real time, decoupled from how
## fast things move: one game day takes real_seconds_per_day real seconds, 12 minutes by default,
## which makes one game minute half a real second. A bus lap of ten real minutes then takes most of a
## game day.
##
## The pace is the project setting DAY_LENGTH_SETTING (real minutes per game day), read when a
## session's clock is made: change it in the Project Settings or an override.cfg before starting a
## map. Changing it in a running game does nothing until the next map start.
##
## Time only counts while the world runs: the clock advances with _process()'s delta, which already
## follows Engine.time_scale. Pause and fast-forward (later steps) therefore act on the clock without
## any extra code here.
##
## Made by WorldServicesCoordinator, one per session (Managers.clock), and started with the other
## services; a new session starts again at Day 1, START_MINUTE. Not saved yet: there is no savegame.
class_name GameClock extends Node

## Emitted when the clock shows a new minute (about twice a real second at normal speed): the
## HUD redraws its label then. `minutes` = game minutes since Day 1, 00:00.
signal minute_changed(minutes: int)
## Emitted when a new day begins (midnight), with its number (Day 2 is the first one emitted).
## Later steps (monthly tick, costs) build on this.
signal day_started(day: int)

## Project setting: how many real minutes one game day takes at normal speed.
const DAY_LENGTH_SETTING: String = "hinterland/clock/real_minutes_per_day"
## Its default when the setting is missing or not above zero. User decision 2026-12-03: 1 day = 2 minutes; 6 minutes since
## 2026-12-19, 12 since 2026-12-25: a day should feel like a good time, and a trip across the map fit into it.
const DEFAULT_REAL_MINUTES_PER_DAY: float = 12.0
const MINUTES_PER_DAY: int = 24 * 60
## Time of day a new game starts at, in minutes after midnight: 07:00, so a new game opens with
## the morning sun (user decision 2026-12-19; it was midday before Sky3D brought a day/night sky).
const START_MINUTE: int = 7 * 60
## Whether the HUD label shows minutes. Off since 2026-12-19 (user): minutes flying past feel
## stressful, so the label shows the full hour only ("Day 1, 12:00" until 13:00). The clock itself
## still counts minutes, and minute_changed still fires; switch this on to see them again.
const SHOW_MINUTES: bool = false

## Real seconds one game day takes at normal speed, from DAY_LENGTH_SETTING when the clock is made.
var real_seconds_per_day: float = configured_minutes_per_day() * 60.0
## Game minutes since Day 1, 00:00, with the fraction of the current minute.
var elapsed_minutes: float = START_MINUTE
## Real seconds the world has run this session (paused time not counted, fast-forward counted
## faster). For things measured in seconds rather than game time, such as line spacing.
var world_seconds: float = 0.0


func _process(delta: float) -> void:
	advance(delta)


## Move the clock on by `seconds` of world time (real seconds at normal speed), emitting
## minute_changed and day_started for what was passed. Called every frame; tests call it directly.
func advance(seconds: float) -> void:
	if seconds <= 0.0:
		return
	world_seconds += seconds
	_add_minutes(seconds * MINUTES_PER_DAY / real_seconds_per_day)


## Jump the clock `minutes` game minutes ahead at once (debug key N, sky plan 2b: see the evening
## or night without waiting). Days passed are announced like in advance(); world_seconds stays,
## because no world time ran: things timed in seconds (line spacing) do not jump with the clock.
func skip_minutes(minutes: float) -> void:
	if minutes <= 0.0:
		return
	_add_minutes(minutes)


## Adds game minutes and emits minute_changed and day_started for what was passed.
func _add_minutes(minutes: float) -> void:
	var before: int = whole_minutes()
	elapsed_minutes += minutes
	var after: int = whole_minutes()
	if after == before:
		return
	# A long frame (or a test) can pass several midnights at once: announce each day in turn.
	for day: int in range(day_of(before) + 1, day_of(after) + 1):
		day_started.emit(day)
	minute_changed.emit(after)


## Real minutes per game day as DAY_LENGTH_SETTING sets it; DEFAULT_REAL_MINUTES_PER_DAY when it is
## missing, not a number or not above zero (a day of no length would make time run infinitely fast).
static func configured_minutes_per_day() -> float:
	var value: Variant = ProjectSettings.get_setting(DAY_LENGTH_SETTING, DEFAULT_REAL_MINUTES_PER_DAY)
	if (value is float or value is int) and float(value) > 0.0:
		return float(value)
	push_warning("%s must be a number above 0, got %s; using %s" % [DAY_LENGTH_SETTING, value, DEFAULT_REAL_MINUTES_PER_DAY])
	return DEFAULT_REAL_MINUTES_PER_DAY


## Whole game minutes since Day 1, 00:00.
func whole_minutes() -> int:
	return floori(elapsed_minutes)


## The time of day in hours, with the fraction of the hour: 7.5 is 07:30. For the sky
## (DayEnvironment.time_of_day), which moves the sun smoothly, not minute by minute.
func hours_of_day() -> float:
	return fmod(elapsed_minutes, MINUTES_PER_DAY) / 60.0


## The clock as the HUD shows it: "Day 1, 12:00" through 12:59 while SHOW_MINUTES is off, else
## "Day 1, 12:02".
func label() -> String:
	return format(whole_minutes(), SHOW_MINUTES)


## The day number (1 for the first day) at `minutes` game minutes since Day 1, 00:00.
@warning_ignore("integer_division")
static func day_of(minutes: int) -> int:
	return minutes / MINUTES_PER_DAY + 1


## `minutes` game minutes since Day 1, 00:00 as "Day <n>, HH:MM", 24-hour format. Without
## `with_minutes` the minutes always read 00: the hour so far, rounded down.
@warning_ignore("integer_division")
static func format(minutes: int, with_minutes: bool = true) -> String:
	var of_day: int = minutes % MINUTES_PER_DAY
	var shown_minutes: int = of_day % 60 if with_minutes else 0
	return "Day %d, %02d:%02d" % [day_of(minutes), of_day / 60, shown_minutes]
