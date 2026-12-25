@icon("res://assets/icons/icon_industry_connection_white.svg")
## A delivery that would make sense between two industries, seen from one of them: `partner` makes `good` and
## `industry` needs it (a source), or the other way round (a target). Only a possibility from their recipes; whether
## anything drives there is another matter. IndustryConnectionFinder makes them.
##
## Not to be confused with StationIndustryConnection, which says at which station an industry really trades.
class_name PossibleIndustryConnection extends RefCounted

enum Direction { FROM, TO }

## FROM: the partner is a source. TO: the partner is a target.
var direction: Direction
var good: StringName
## The one it is seen from.
var industry: IndustryData
var partner: IndustryData
## Straight line between the two in kilometres of the game world (MapDistance).
var distance_km: float
## Whoever receives the good can also run without it (TransformedGood.boost).
var optional: bool
## How much of the good waits at its producer, in units. Only filled in by IndustryConnectionFinder.all_between().
var waiting: float = 0.0


func _init(_direction: Direction, _good: StringName, _industry: IndustryData, _partner: IndustryData,
		_distance_km: float, _optional: bool) -> void:
	direction = _direction
	good = _good
	industry = _industry
	partner = _partner
	distance_km = _distance_km
	optional = _optional
