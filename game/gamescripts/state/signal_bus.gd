class_name Signals extends Node

@warning_ignore("unused_signal")
signal all_types_initialized()

## One category has loaded; the complete catalog may still be initializing.
@warning_ignore("unused_signal")
signal type_catalog_loaded(type_name: StringName)

@warning_ignore("unused_signal")
signal types_initialization_failed(error: int)

@warning_ignore("unused_signal")
signal map_list_loaded(map_list: Array[MapData])

@warning_ignore("unused_signal")
signal map_selected(map_obj: MapData)

#region Actions
@warning_ignore("unused_signal")
signal request_spawn_action(depot_num: int)

@warning_ignore("unused_signal")
signal request_road_vehicle_spawn(depot: RoadDepotData)

@warning_ignore("unused_signal")
signal request_tram_vehicle_spawn(depot: TramDepotData)
#endregion

#region UI
@warning_ignore("unused_signal")
signal dialog_vehicle_selection(veh_type_key: String)
#endregion

@warning_ignore("unused_signal")
signal ui_mode_switched(mode: Enums.UiMode)

#region World
@warning_ignore("unused_signal")
signal terrain_initialized(container: WorldMapScene)

@warning_ignore("unused_signal")
signal world_update()

@warning_ignore("unused_signal")
signal scene_root_ready()

@warning_ignore("unused_signal")
signal services_initialized()

@warning_ignore("unused_signal")
signal map_spawned(container: WorldMapScene)
#endregion

#region Vehicles
@warning_ignore("unused_signal")
signal player_entered_train(train3d: Train3D)

@warning_ignore("unused_signal")
signal player_exited_train()

@warning_ignore("unused_signal")
signal player_entered_road_vehicle(vehicle: RoadVehicle3D)

@warning_ignore("unused_signal")
signal player_exited_road_vehicle()

## A vehicle is being scrapped (VehicleScrapper): emitted after it left its route and line, just
## before it is freed, so `vehicle` is still valid during the call. `line_num` is the line it ran
## on (0: own route), for whatever keeps a line's vehicles in step, e.g. spacing them out.
@warning_ignore("unused_signal")
signal vehicle_scrapped(vehicle: Node, line_num: int)

## The company earned `amount` DM (CompanyData.record_delivery) at `site`: the vehicle that delivered
## passengers, or the industry that used delivered cargo; null when unknown. IncomePopups shows it.
@warning_ignore("unused_signal")
signal income_earned(amount: float, site: Node3D)

## The company paid `cost` DM for cargo loaded at `site`, the vehicle or the player (InventoryTransferService).
## IncomePopups shows it.
@warning_ignore("unused_signal")
signal goods_bought(cost: float, site: Node3D)

## Show the player a short note floating up at `site`, e.g. "3 off · 5 on" above a bus whose doors
## they opened; `refused` when it says why something could not be done. IncomePopups shows it.
@warning_ignore("unused_signal")
signal place_note(note: String, site: Node3D, refused: bool)

## `amount` passengers waiting at `interchange` for interchange `target_num` gave up and went home
## (lines plan 7b, StationGoodsSpawner.send_home()). Town satisfaction counts them (7c).
@warning_ignore("unused_signal")
signal passengers_gave_up(interchange: InterchangeData, target_num: int, amount: int)

## Someone living in `origin` wanted to go to `destination`, but could not even start waiting: no station
## near one of the houses, or no room at the stop. `reason` is an UnservedTrip.Reason (an int here, so this
## autoload needs no gameplay class). UnservedTrips counts them.
@warning_ignore("unused_signal")
signal trip_failed(origin: ResidenceBuildingData, destination: ResidenceBuildingData, reason: int)

## `amount` passengers boarded a carrier (vehicle, train or the player) from the stop stock `stock`,
## an interchange's shared inventory (InventoryTransferService.transfer()). Town satisfaction counts
## them (lines plan 7c, TownSatisfaction).
@warning_ignore("unused_signal")
signal passengers_boarded(stock: GoodsInventory, amount: int)
#endregion

#region Rails
@warning_ignore("unused_signal")
signal rails_loaded(rails: Array[RailTrackData])

@warning_ignore("unused_signal")
signal rail_spawned(rail_container: RailTrack3D)

@warning_ignore("unused_signal")
signal rails_spawned(containers: Array[RailTrack3D])

#endregion

#region Roads 
@warning_ignore("unused_signal")
signal roads_loaded(rails: Array[RoadData])

@warning_ignore("unused_signal")
signal road_spawned(road_container: RoadWay3D)

@warning_ignore("unused_signal")
signal roads_spawned()
#endregion

#region Stations
@warning_ignore("unused_signal")
signal stations_loaded(station_objs: Array[RailStationData])

@warning_ignore("unused_signal")
signal rail_stops_spawned()

@warning_ignore("unused_signal")
signal train_entered_station(station: RailStation3D, train3d: Train3D)

@warning_ignore("unused_signal")
signal train_exited_station(station: RailStation3D, train3d: Train3D)

@warning_ignore("unused_signal")
signal player_entered_station(station: RailStation3D)

@warning_ignore("unused_signal")
signal player_exited_station(station: RailStation3D)
#endregion

#region Residential Buildings
@warning_ignore("unused_signal")
signal res_bld_types_loaded()

@warning_ignore("unused_signal")
signal town_buildings_spawned()
#endregion

#region Towns
@warning_ignore("unused_signal")
signal town_spawned(town: TownData)

@warning_ignore("unused_signal")
signal towns_spawned()

@warning_ignore("unused_signal")
signal towns_loaded()
#endregion

#region Industries
@warning_ignore("unused_signal")
signal industry_loaded(industry: IndustryData)

@warning_ignore("unused_signal")
signal industries_loaded(industries: Array[IndustryData])

@warning_ignore("unused_signal")
signal industry_spawned(container: Industry3D)

@warning_ignore("unused_signal")
signal industries_spawned()
#endregion

#region Input
@warning_ignore("unused_signal")
signal mouse_click(event: InputEventMouseButton)

@warning_ignore("unused_signal")
signal unhandled_collider_click(collider: Node3D)
#endregion

#region UI
## Keyboard-controlled presentation mode; the radial menu remains available.
@warning_ignore("unused_signal")
signal cinematic_mode_changed(enabled: bool)

@warning_ignore("unused_signal")
signal ui_update_tick()

## The world was paused (true) or runs again (false); see WorldPause.
@warning_ignore("unused_signal")
signal world_pause_changed(paused: bool)
#endregion
