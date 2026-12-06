class_name RoadVehicleTypesLoader extends AbstractVehicleTypesLoader

const CATALOG_PATH = "res://game/jsondata/road_vehicle_types.json"

func _init() -> void:
	catalog_path = CATALOG_PATH

func _domain_label() -> String:
	return "road"

func _map_entry(entry: Dictionary) -> VehicleTypeData:
	return VehicleMapper.road_type_dict_to_class(entry)
