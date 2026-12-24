@icon("res://assets/icons/icon_gears_white.png")
extends Node

## Session-scoped services are published together by their coordinator.
var world_services: WorldServicesCoordinator

func are_world_services_initialized() -> bool:
	return is_instance_valid(self.world_services) and self.world_services.is_initialized

#region Map & Terrain
@export var map_list_loader: MapLoader
@export var map_spawner: MapSpawner

#endregion

#region Infrastructure
@export var rails: RailsLoader
@export var forks: RailJunctionLoader
@export var roads: RoadsLoader
@export var tram_tracks: TramTracksLoader
@export var stations: StationsHolder
@export var interchanges: InterchangesLoader
@export var road_stops: RoadStopsLoader
## Passengers on automatic routes: running routes, best ways and boarding (PassengerTransitManager).
@export var passenger_transit: PassengerTransitManager

@export var depots: DepotLoader
@export var vehicles: VehiclePlacer
## Transit lines: routes several vehicles share (LineStore). Data only, so no scene node: the world
## services create a fresh store per session.
var lines: LineStore
## Passenger trips that failed lately, by town (UnservedTrips). Data only, fresh per session like the lines.
var unserved_trips: UnservedTrips
#endregion

#region Time
## The game clock: days and time of day (GameClock). Made by the world services per session.
var clock: GameClock
#endregion

#region Locations
@export var towns: TownPlacer
@export var town_buildings: TownBuildingHolder

@export var industries: IndustrySpawner
@export var eraser: EraserManager
@export var construction: ConstructionManager
@export var prospecting: ProspectingManager
#endregion
