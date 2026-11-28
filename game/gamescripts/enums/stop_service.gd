## How a vehicle serves a route point (RoutePoint.service), as named constants instead of a numbered
## enum: each value is a StringName equal to its own constant name, so a stored value keeps its meaning
## whatever is added or reordered here (see EnumInfrDomain).
##
## - AUTO: the game decides what to load and unload (StopServiceRules): goods the stop's industries
##   need come off, goods a later stop needs go on, passengers board and alight automatically. The
##   default for new stops, so a plain route works without setting anything up.
## - CUSTOM: the player's own load and unload actions (RoutePoint.actions) and passenger checkbox
##   (RoutePoint.serve_passengers). Plans made before AUTO existed are CUSTOM, so they keep working.
## - PASS_THROUGH: the vehicle drives via the point without stopping or serving it.
class_name EnumStopService extends RefCounted

const AUTO := &"AUTO"
const CUSTOM := &"CUSTOM"
const PASS_THROUGH := &"PASS_THROUGH"

const ALL: Array[StringName] = [AUTO, CUSTOM, PASS_THROUGH]

static func is_valid(value: Variant) -> bool:
	return (value is String or value is StringName) and StringName(value) in ALL

## The mode for a stored value, or CUSTOM when it names none (the behaviour of old plans).
static func from_key(value: Variant) -> StringName:
	return StringName(value) if is_valid(value) else CUSTOM

## Short label for lists and dropdowns.
static func title(mode: StringName) -> String:
	match mode:
		AUTO: return "Auto"
		PASS_THROUGH: return "Pass through"
	return "Custom"
