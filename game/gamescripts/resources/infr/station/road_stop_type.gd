## A kind of bus or tram stop the player can build: only a sign, a shelter, or a place to drop off cargo. Each has its own
## price and reach. Listed in game/jsondata/road_stop_types.json (RoadStopTypeCatalog); a stop keeps the key in
## AbstractStation.station_type.
@icon("res://assets/icons/icon_station_white.png")
class_name RoadStopType extends Resource

## The shelter, for kinds without a model of their own. The same scene as BusStop3D.SHELTER_SCENE.
const DEFAULT_MODEL_PATH: String = "res://assets/meshes/infr/road/bus_stop_1/mesh_bus_top_1.tscn"

@export var key: String
@export var display_name: String
## What building one costs.
@export var cost: int = 0
## How far homes may be away, in metres. Used by StationReach.
@export_range(0.0, 200.0, 1.0, "or_greater", "suffix:m") var passenger_reach: float = 0.0
## The same for industries.
@export_range(0.0, 200.0, 1.0, "or_greater", "suffix:m") var cargo_reach: float = 0.0
## What it looks like: a scene that runs along Z with the road at -X, with a ClickableCollider of its own. A kind without
## one yet looks like a shelter.
@export_file("*.tscn") var model_scene_path: String = ""


## The scene to show in the world and in the build preview.
func model_scene() -> PackedScene:
	var scene: PackedScene = load(model_scene_path) as PackedScene if not model_scene_path.is_empty() else null
	return scene if scene != null else load(DEFAULT_MODEL_PATH)


## How far it reaches, in metres: industries with `cargo`, else homes.
func reach(cargo: bool) -> float:
	return cargo_reach if cargo else passenger_reach


## The reach in words: "Reaches homes and industries within 60 m".
func describe_reach() -> String:
	var homes: String = InventoryPresentationHelper.quantity(passenger_reach)
	if passenger_reach == cargo_reach:
		return "Reaches homes and industries within %s m" % homes
	return "Reaches homes within %s m, industries within %s m" % [homes, InventoryPresentationHelper.quantity(cargo_reach)]
