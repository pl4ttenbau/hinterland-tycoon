## Spaces the vehicles of a line out along it (lines plan step 4): a vehicle that has served a stop
## leaves only once the line's gap has passed since the vehicle ahead left that stop. The plan
## executors ask wait() at a stop and call record_departure() when they leave it.
##
## The gap is the line's lap time divided by its vehicles, so three buses on a 15-minute round run
## every 5 minutes, and a fourth bus tightens that to under 4 by itself. The lap time is measured
## from the vehicles' own laps, minus the time they spent holding: counted in, holds would lengthen
## the lap, the gap and so the holds, without end. Until a lap is measured, START_GAP staggers the
## vehicles' first departures so they don't leave as one bunch.
##
## The log lives on the TransitLine as runtime state (never saved, like the lines themselves). The
## leading vehicle never waits for the one behind, so holds can't lock each other.
##
## Time is the world's running time in seconds (GameClock.world_seconds): it stands still while the
## world is paused and runs faster when fast-forwarded, like the vehicles. Without a session clock
## (tools, some tests) it falls back to real time; tests set test_now.
class_name LineSpacing extends RefCounted

## Gap in seconds between departures before a lap has been measured.
const START_GAP: float = 20.0
## Weight of a new lap measurement against the running lap time: a moving average, so one slow lap
## behind a tractor doesn't throw the whole line out.
const LAP_SMOOTHING: float = 0.3

## When not negative, the time in seconds now() reports (tests).
static var test_now: float = -1.0


## Seconds the world has run this session (Managers.clock), real seconds since the engine started
## when there is no clock, or test_now.
static func now() -> float:
	if test_now >= 0.0:
		return test_now
	var clock: GameClock = Managers.clock
	if is_instance_valid(clock):
		return clock.world_seconds
	return Time.get_ticks_msec() / 1000.0


## The wanted gap between two vehicles of `line` in seconds, with `vehicles` on it: the lap time
## shared among them, START_GAP while no lap is measured, 0 for a single vehicle (nobody to wait for).
static func gap(line: TransitLine, vehicles: int) -> float:
	if line == null or vehicles <= 1:
		return 0.0
	return line.lap_seconds / vehicles if line.lap_seconds > 0.0 else START_GAP


## How many seconds a vehicle of `line` that is done at point `index` should still wait there, 0 to
## leave now: the gap minus the time since the line's last departure from that point.
static func wait(line: TransitLine, index: int, vehicles: int) -> float:
	if line == null or not line.departures.has(index):
		return 0.0
	return maxf(0.0, float(line.departures[index]) + gap(line, vehicles) - now())


## Log that the vehicle with instance id `vehicle_id` leaves point `index` of `line` now, having held
## `held_total` seconds for spacing so far in all. When the same vehicle left this point before, the
## time since, minus what it held in between, is one lap and updates the line's lap time.
static func record_departure(line: TransitLine, index: int, vehicle_id: int, held_total: float) -> void:
	if line == null:
		return
	var time: float = now()
	line.departures[index] = time
	var key: String = "%d:%d" % [vehicle_id, index]
	var mark: Variant = line.lap_marks.get(key)
	if mark is Array:
		var lap: float = (time - float(mark[0])) - (held_total - float(mark[1]))
		if lap > 0.0:
			line.lap_seconds = lap if line.lap_seconds <= 0.0 else lerpf(line.lap_seconds, lap, LAP_SMOOTHING)
	line.lap_marks[key] = [time, held_total]
