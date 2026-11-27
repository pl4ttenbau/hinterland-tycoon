@icon("uid://r84qkk5fcxhq")
class_name RailVehicleTypesLoader extends AbstractVehicleTypesLoader

const CATALOG_PATH = "res://game/jsondata/rail_vehicle_types.json"

func _init() -> void:
	catalog_path = CATALOG_PATH

func _domain_label() -> String:
	return "rail"

func _map_entry(entry: Dictionary) -> VehicleTypeData:
	return VehicleMapper.rail_type_dict_to_class(entry)
