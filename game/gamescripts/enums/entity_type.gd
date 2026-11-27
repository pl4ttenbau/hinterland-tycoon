## Kinds of game entities, as named constants instead of a numbered enum.
##
## Each value is a StringName equal to its constant name (`STATION == &"STATION"`), so removing or
## reordering a kind never shifts the meaning of another one (as happened with the old NODE_STATION).
## Used by GameEntityData.type and by ClickRef to say what was clicked.
class_name EnumEntityType extends RefCounted

const PLAYER := &"PLAYER"
const VEHICLE := &"VEHICLE"
const TRAIN := &"TRAIN"
const RAIL := &"RAIL"
const RAIL_DEPOT := &"RAIL_DEPOT"
const ROAD := &"ROAD"
const ROAD_DEPOT := &"ROAD_DEPOT"
const STATION := &"STATION"
const TOWN := &"TOWN"
const RESIDENCIAL := &"RESIDENCIAL"
const INDUSTRY := &"INDUSTRY"
const FORK := &"FORK"
const GOOD := &"GOOD"
const DECO_STATIC := &"DECO_STATIC"
const DECO_SPLINE := &"DECO_SPLINE"
const INTERCHANGE := &"INTERCHANGE"
const MARKER := &"MARKER"
const TRAM_TRACK := &"TRAM_TRACK"
const TRAM_DEPOT := &"TRAM_DEPOT"

const ALL: Array[StringName] = [PLAYER, VEHICLE, TRAIN, RAIL, RAIL_DEPOT, ROAD, ROAD_DEPOT, STATION, TOWN,
	RESIDENCIAL, INDUSTRY, FORK, GOOD, DECO_STATIC, DECO_SPLINE, INTERCHANGE, MARKER, TRAM_TRACK, TRAM_DEPOT]

static func is_valid(value: Variant) -> bool:
	return (value is String or value is StringName) and StringName(value) in ALL
