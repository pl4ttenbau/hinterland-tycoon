extends SceneTree
## GameClock (economy plan 1): the "Day 1, 12:02" label, how fast game time runs against real time,
## and the minute and day signals. Self-contained, so no suite is needed: the clock is driven by
## calling advance() directly, never by frames.

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _initialize() -> void:
	test_format()
	test_advance()
	test_day_length_setting()
	print("Game clock tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)

## The label: day number from 1, then the time in 24-hour format with leading zeros.
func test_format() -> void:
	check(GameClock.format(0) == "Day 1, 00:00", "Minute 0 is Day 1, midnight: %s" % GameClock.format(0))
	check(GameClock.format(12 * 60 + 2) == "Day 1, 12:02", "Two minutes past noon: %s" % GameClock.format(12 * 60 + 2))
	check(GameClock.format(1439) == "Day 1, 23:59", "The last minute of Day 1: %s" % GameClock.format(1439))
	check(GameClock.format(1440) == "Day 2, 00:00", "Midnight starts Day 2: %s" % GameClock.format(1440))
	check(GameClock.format(9 * 1440 + 7 * 60 + 5) == "Day 10, 07:05", "Day 10, 07:05: %s" % GameClock.format(9 * 1440 + 7 * 60 + 5))

## Time: a new clock shows Day 1, 12:00; one game day takes two real minutes (12 game minutes a real
## second); minute_changed fires for a new minute, day_started once for every midnight passed.
func test_advance() -> void:
	var clock := GameClock.new()
	var minutes: Array = []
	var days: Array = []
	clock.minute_changed.connect(func(value: int) -> void: minutes.append(value))
	clock.day_started.connect(func(day: int) -> void: days.append(day))
	check(clock.label() == "Day 1, 12:00", "A new game starts at Day 1, 12:00: %s" % clock.label())

	clock.advance(0.05)
	check(clock.label() == "Day 1, 12:00" and minutes.is_empty(), "0.6 game minutes later the label still shows 12:00, no signal")
	clock.advance(0.05)
	check(clock.label() == "Day 1, 12:01" and minutes == [12 * 60 + 1], "1.2 game minutes: 12:01, one minute_changed: %s" % [minutes])

	clock.advance(0.0)
	clock.advance(-5.0)
	check(clock.label() == "Day 1, 12:01" and minutes.size() == 1, "No time or negative time changes nothing")

	# Five real seconds are 60 game minutes.
	clock.advance(5.0)
	check(clock.label() == "Day 1, 13:01", "Five real seconds are one game hour: %s" % clock.label())
	check(days.is_empty(), "No day started yet")

	# One real minute is twelve game hours: from 13:01 past midnight.
	clock.advance(60.0)
	check(clock.label() == "Day 2, 01:01" and days == [2], "Past midnight Day 2 starts, announced once: %s, %s" % [clock.label(), days])

	# One long step over two midnights announces both days, in order.
	clock.advance(240.0)
	check(clock.label() == "Day 4, 01:01" and days == [2, 3, 4], "Two days in one step announce Day 3 and 4: %s, %s" % [clock.label(), days])
	check(is_equal_approx(clock.world_seconds, 305.1), "The world ran 305.1 s: %.2f" % clock.world_seconds)
	clock.free()

## The day length comes from the project setting, read when a clock is made; bad values fall back to
## the default of 2 minutes.
func test_day_length_setting() -> void:
	var setting: String = GameClock.DAY_LENGTH_SETTING
	var before: Variant = ProjectSettings.get_setting(setting, null)
	check(is_equal_approx(GameClock.configured_minutes_per_day(), 2.0), "project.godot sets 2 real minutes a day: %s" % GameClock.configured_minutes_per_day())
	ProjectSettings.set_setting(setting, 4.0)
	var slow := GameClock.new()
	ProjectSettings.set_setting(setting, 1.0)
	slow.advance(60.0)
	check(slow.label() == "Day 1, 18:00", "At 4 minutes a day, one real minute is 6 game hours: %s" % slow.label())
	slow.free()
	for bad: Variant in [0.0, -3.0, "fast"]:
		ProjectSettings.set_setting(setting, bad)
		check(is_equal_approx(GameClock.configured_minutes_per_day(), GameClock.DEFAULT_REAL_MINUTES_PER_DAY),
			"%s falls back to the default" % [bad])
	ProjectSettings.set_setting(setting, before)
