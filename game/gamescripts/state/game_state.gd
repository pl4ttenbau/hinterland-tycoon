@icon("uid://r84qkk5fcxhq")
extends Node

# == PLAYER ==
@export var player: PlayerAvatar
@export var active_cam: Camera3D

# == PRE-WORLD-LOADING ==
@export var game_maps: Array[MapData]
@export var selected_map_name: String
@export var loaded_map: MapData 

# == STATIC ==
@export var towns: Array[TownData] = []

@export var industries: Array[IndustryData]
@export var world_container: WorldMapScene

@export var res_blds: Array[ResidenceBuildingData] = []

@export var res_bld_containers: Array[Residence3D] = []
@export var ind_bld_containers: Array[Industry3D] = []

# == INFR ==
@export var station_objs: Array[RailStationData] = []

@export var rail_depots: Array[RailDepotData] = []

@export var road_depots: Array[RoadDepotData] = []

@export var tram_depots: Array[TramDepotData] = []

@export var trains: Array[Train3D] = []

@export var vehicles: Array[Train3D] = []
