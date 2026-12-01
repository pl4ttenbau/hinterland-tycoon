## Kinds of game entities, as named constants instead of a numbered enum.
##
## Each value is a StringName equal to its constant name (`STOP == &"STOP"`), so removing or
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
## One physical stop: a road stop (bus shelter) or a rail platform, standing on one road or track
## (AbstractStation: RoadStationData, RailStationData). Vehicles stop and load here; several stops can
## belong to one interchange. Was STATION until 2026-12-01, which read like the whole station.
const STOP := &"STOP"
const TOWN := &"TOWN"
const RESIDENCIAL := &"RESIDENCIAL"
const INDUSTRY := &"INDUSTRY"
const FORK := &"FORK"
const GOOD := &"GOOD"
const DECO_STATIC := &"DECO_STATIC"
const DECO_SPLINE := &"DECO_SPLINE"
## A station in the passenger's sense: the named group of stops that belong together ("Stralsund
## Hbf": its platforms and the bus stops in front), sharing one stock and one name (InterchangeData).
## Passengers travel between interchanges; vehicles only ever stand at its stops.
const INTERCHANGE := &"INTERCHANGE"
const MARKER := &"MARKER"
const TRAM_TRACK := &"TRAM_TRACK"
const TRAM_DEPOT := &"TRAM_DEPOT"

const ALL: Array[StringName] = [PLAYER, VEHICLE, TRAIN, RAIL, RAIL_DEPOT, ROAD, ROAD_DEPOT, STOP, TOWN,
	RESIDENCIAL, INDUSTRY, FORK, GOOD, DECO_STATIC, DECO_SPLINE, INTERCHANGE, MARKER, TRAM_TRACK, TRAM_DEPOT]

static func is_valid(value: Variant) -> bool:
	return (value is String or value is StringName) and StringName(value) in ALL
