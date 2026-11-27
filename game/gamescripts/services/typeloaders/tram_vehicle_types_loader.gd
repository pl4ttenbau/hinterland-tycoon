## Tram vehicles have their own catalog, so neither the rail depot picker nor the road
## spawn dialog offers them (both filter by their own type class).
class_name TramVehicleTypesLoader extends AbstractVehicleTypesLoader

const CATALOG_PATH = "res://game/jsondata/tram_vehicle_types.json"

func _init() -> void:
	catalog_path = CATALOG_PATH

func _domain_label() -> String:
	return "tram"

func _map_entry(entry: Dictionary) -> VehicleTypeData:
	return VehicleMapper.tram_type_dict_to_class(entry)
