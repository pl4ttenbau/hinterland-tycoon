## The game's own clock (economy plan step 1): days and time of day in the game world, shown in the
## HUD as "Day 1, 12:02" (24-hour format).
##
## Why a clock of its own: vehicles drive at real speed, but an economy needs days (and later months)
## to book running costs and profits. So the calendar runs faster than real time, decoupled from how
## fast things move: one game day takes REAL_SECONDS_PER_DAY real seconds (2 minutes), which makes
## one game minute 1/12 of a real second. A bus lap of ten real minutes then takes five game days.
##
## Time only counts while the world runs: the clock advances with _process()'s delta, which already
## follows Engine.time_scale. Pause and fast-forward (later steps) therefore act on the clock without
## any extra code here.
##
## Made by WorldServicesCoordinator, one per session (Managers.clock), and started with the other
## services; a new session starts again at Day 1, START_MINUTE. Not saved yet: there is no savegame.
class_name GameClock extends Node

## Emitted when the clock shows a new minute (up to 12 times a real second at normal speed): the
## HUD redraws its label then. `minutes` = game minutes since Day 1, 00:00.
signal minute_changed(minutes: int)
## Emitted when a new day begins (midnight), with its number (Day 2 is the first one emitted).
## Later steps (monthly tick, costs) build on this.
signal day_started(day: int)

## Real seconds one game day takes at normal speed. User decision 2026-12-03: 1 day = 2 minutes.
const REAL_SECONDS_PER_DAY: float = 120.0
const MINUTES_PER_DAY: int = 24 * 60
## Time of day a new game starts at, in minutes after midnight: 12:00, midday.
const START_MINUTE: int = 12 * 60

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
	var before: int = whole_minutes()
	world_seconds += seconds
	elapsed_minutes += seconds * MINUTES_PER_DAY / REAL_SECONDS_PER_DAY
	var after: int = whole_minutes()
	if after == before:
		return
	# A long frame (or a test) can pass several midnights at once: announce each day in turn.
	for day: int in range(day_of(before) + 1, day_of(after) + 1):
		day_started.emit(day)
	minute_changed.emit(after)


## Whole game minutes since Day 1, 00:00.
func whole_minutes() -> int:
	return floori(elapsed_minutes)


## The clock as the HUD shows it, e.g. "Day 1, 12:02".
func label() -> String:
	return format(whole_minutes())


## The day number (1 for the first day) at `minutes` game minutes since Day 1, 00:00.
@warning_ignore("integer_division")
static func day_of(minutes: int) -> int:
	return minutes / MINUTES_PER_DAY + 1


## `minutes` game minutes since Day 1, 00:00 as "Day <n>, HH:MM", 24-hour format.
@warning_ignore("integer_division")
static func format(minutes: int) -> String:
	var of_day: int = minutes % MINUTES_PER_DAY
	return "Day %d, %02d:%02d" % [day_of(minutes), of_day / 60, of_day % 60]
