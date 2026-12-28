## Shared game and editor enums; the Enums autoload exposes these definitions.
## Only for values that never leave memory. Anything stored in scenes or JSON, or shared across
## domains, is a StringName-constant class in enums/ (EnumInfrDomain, EnumEntityType, EnumBuildTool),
## so removing or reordering a value cannot shift what saved numbers mean.
class_name GameEnums extends Node

## UNKNOWN also covers unpowered vehicles; has_motor remains the propulsion flag.
enum MotorType {
	UNKNOWN = -1,
	STEAM,
	DIESEL,
	ELECTRIC,
	## Drawn by a mule, donkey or horse: has_motor is true, since it moves by itself.
	ANIMAL
}

enum Location {
	NORTHERN_GERMANY,
	SOUTHERN_GERMANY,
	POLAND,
	SOVIET_UNION
}

enum EnumStartOrEnd {
	START = 0,
	END = 1
}

enum TownSize {
	POI,
	SETTLEMENT,
	VILLAGE,
	VILAGE_TOWN,
	TOWN,
	CITY
}

enum PathDirection {
	TRACK_NODES_INCREASE, 
	TRACK_NODES_DECREASE,
	STOP
}

## Physical side when facing along increasing road node indices.
enum RoadSide {
	LEFT,
	RIGHT,
	BOTH
}

## Directions of travel served by a road stop.
enum RoadStopDirection {
	ROAD_NODES_INCREASE,
	ROAD_NODES_DECREASE,
	BOTH_DIRECTIONS
}

enum UiMode {
	WALKING,
	BUILD_INFR,
	BUILD_STRUCTURE,
	DRIVING
}

## IDs for the editor toolbar's enum-keyed Button lookup.
## Tool behavior stays in the plugin until tools become individual classes.
enum EnumEditorTool { NONE, BUILD_TOWN, CREATE_ROAD, CREATE_RAIL, SELECT_OBJECT, CREATE_INTERCHANGE, ADD_STOP, CREATE_PATH_DECO }
