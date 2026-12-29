## A line: one route that several vehicles share, the player-facing unit of a transit network
## ("Line 3: Knieper - Hauptbahnhof"). A vehicle's own route plan is what one vehicle drives; a line
## is what the timetable poster shows, and from step 3 of the lines plan its vehicles drive the
## line's plan and space themselves out along it.
##
## Data only, like the other Resources (see MVC architecture): who keeps the lines, numbers them and
## checks names is the LineStore; who drives them is the vehicles' plan executors. Not saved yet,
## since no part of the game state is: lines live for one session.
class_name TransitLine extends Resource

## Unique within a session's LineStore, from 1. 0 means "not stored yet".
@export var num: int = 0
## What the player called it. Empty means "Line <num>" (display_name()).
@export var line_name: String = ""
## The vehicles that may run on it, as an EnumInfrDomain value: ROAD for buses and trucks, TRAM for
## trams. One line, one kind of vehicle, as the route is checked against one network.
@export var mode: StringName = EnumInfrDomain.ROAD
## The line's colour in lists (and later on maps and signs). LineStore.create() gives each line a
## generated one (LineColors.for_number()); the player may pick another.
@export var color: Color = Color(0.8, 0.8, 0.8)
## The route every vehicle on the line drives. Edited in place by the Line Manager (later step);
## vehicles get their own copy when they start (step 3).
@export var plan: RoutePlan = RoutePlan.new()

## What its vehicles earned and carried while they ran on it. Runtime only, like the lines themselves.
var account := TransportAccount.new()

## Spacing log (LineSpacing), runtime only and never saved: point index → when the line's last vehicle
## left that point, in LineSpacing.now() seconds.
var departures: Dictionary = {}
## The measured time for one round of the line in seconds, holds left out; 0 until measured.
var lap_seconds: float = 0.0
## Per vehicle and point ("<instance id>:<index>"): [when it last left there, its total hold time
## then], from which LineSpacing measures its next lap.
var lap_marks: Dictionary = {}


## The name for lists and messages: the player's name, or "Line 3" when it has none.
func display_name() -> String:
	var trimmed: String = line_name.strip_edges()
	return trimmed if not trimmed.is_empty() else "Line %d" % num


## Whether the line's route visits stop `stop_num` (StopEraser refuses to erase it then).
func references_stop(stop_num: int) -> bool:
	return plan != null and plan.references_stop(stop_num)


## Whether the line's vehicles stop at the station of `stop`: at any stop of its interchange, or at `stop`
## itself when it has none. Lines that only drive through don't count.
func calls_at_station(stop: AbstractStation) -> bool:
	if plan == null or stop == null:
		return false
	var stops: Array[AbstractStation] = stop.interchange.stops if stop.interchange != null else ([stop] as Array[AbstractStation])
	for candidate: AbstractStation in stops:
		if candidate != null and plan.calls_at(candidate.num):
			return true
	return false
