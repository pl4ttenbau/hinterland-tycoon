@tool
class_name VehicleMapper extends RefCounted

static func type_dict_to_class(data: Dictionary) -> VehicleTypeData:
	if not _is_valid(data):
		return null
	var definition := VehicleTypeData.new()
	_apply_fields(definition, data)
	return definition

static func rail_type_dict_to_class(data: Dictionary) -> RailVehicleTypeData:
	# The catalog implies the domain; keep it on runtime definitions for shared code.
	var rail_data: Dictionary = data.duplicate(true)
	var infrastructure: Variant = rail_data.get("usable_infr")
	if not infrastructure is Dictionary:
		push_error("Rail vehicle requires an infrastructure definition")
		return null
	if infrastructure.has("domain") and infrastructure["domain"] != EnumInfrDomain.RAIL:
		push_error("Rail vehicle catalog contains a non-rail definition")
		return null
	infrastructure["domain"] = String(EnumInfrDomain.RAIL)
	if not _is_valid(rail_data):
		return null
	var definition := RailVehicleTypeData.new()
	_apply_fields(definition, rail_data)
	if not rail_data.get("mandatory_tender_key", "") is String or not rail_data.get("is_tender", false) is bool:
		push_error("Rail vehicle %s has invalid tender fields" % definition.key)
		return null
	definition.mandatory_tender_key = rail_data.get("mandatory_tender_key", "")
	definition.is_tender = rail_data.get("is_tender", false)
	if (definition.is_tender and (definition.has_motor or not definition.mandatory_tender_key.is_empty())) \
			or (not definition.mandatory_tender_key.is_empty() and not definition.has_motor):
		push_error("Rail vehicle %s has conflicting tender fields" % definition.key)
		return null
	return definition

## Tram catalog entries name no domain (the catalog implies TRAM) and no gauge subtype:
## all tram track is 1000 mm, so a subtype could only ever be wrong.
static func tram_type_dict_to_class(data: Dictionary) -> TramVehicleTypeData:
	var tram_data: Dictionary = data.duplicate(true)
	var infrastructure: Variant = tram_data.get("usable_infr", {})
	if not infrastructure is Dictionary:
		push_error("Tram vehicle %s has an invalid infrastructure definition" % tram_data.get("key", ""))
		return null
	if infrastructure.has("domain") and infrastructure["domain"] != EnumInfrDomain.TRAM:
		push_error("Tram vehicle catalog contains a non-tram definition")
		return null
	if not String(infrastructure.get("subtype", "")).is_empty():
		push_error("Tram vehicle %s names a gauge, but all tram track is 1000 mm" % tram_data.get("key", ""))
		return null
	infrastructure["domain"] = String(EnumInfrDomain.TRAM)
	tram_data["usable_infr"] = infrastructure
	if not _is_valid(tram_data):
		return null
	var definition := TramVehicleTypeData.new()
	_apply_fields(definition, tram_data)
	return definition

static func road_type_dict_to_class(data: Dictionary) -> RoadVehicleTypeData:
	var road_data: Dictionary = data.duplicate(true)
	var infrastructure: Variant = road_data.get("usable_infr")
	if not infrastructure is Dictionary:
		push_error("Road vehicle requires an infrastructure definition")
		return null
	if infrastructure.has("domain") and infrastructure["domain"] != EnumInfrDomain.ROAD:
		push_error("Road vehicle catalog contains a non-road definition")
		return null
	infrastructure["domain"] = String(EnumInfrDomain.ROAD)
	# Unknown capacity is different from a vehicle with an explicitly empty capacity.
	if road_data.get("capacity") == null:
		road_data.erase("capacity")
	if not _is_valid(road_data, true):
		return null
	var definition := RoadVehicleTypeData.new()
	for field: String in ["width_metres", "height_metres", "payload_tonnes", "wheelbase_metres"]:
		var value: Variant = road_data.get(field)
		if value != null and (not _is_number(value) or not is_finite(float(value)) \
				or value < 0 or (value == 0 and field != "payload_tonnes")):
			push_error("Road vehicle %s has an invalid %s" % [road_data["key"], field])
			return null
		definition.set(field, float(value) if value != null else null)
	for field: String in ["axle_offset_metres", "model_yaw_degrees"]:
		var value: Variant = road_data.get(field, 0.0)
		if not _is_number(value) or not is_finite(float(value)):
			push_error("Road vehicle %s has an invalid %s" % [road_data["key"], field])
			return null
		definition.set(field, float(value))
	if road_data.has("drive_animation"):
		var problem: String = DriveAnimationData.validation_error(road_data["drive_animation"])
		if not problem.is_empty():
			push_error("Road vehicle %s: %s" % [road_data["key"], problem])
			return null
		definition.drive_animation = DriveAnimationData.of_dict(road_data["drive_animation"])
	_apply_fields(definition, road_data)
	return definition

static func _apply_fields(definition: VehicleTypeData, data: Dictionary) -> void:
	definition.key = data["key"]
	definition.display_name = data["display_name"]
	definition.model_scene_path = data["model_scene_path"]
	definition.max_speed_kmh = int(data["max_speed_kmh"]) if data.get("max_speed_kmh") != null else null
	definition.has_motor = data["has_motor"]
	definition.motor_type = GameEnums.MotorType.get(data.get("motor_type", "UNKNOWN"))
	definition.length_metres = float(data.get("length_metres", 0.0))
	definition.mass_tonnes = float(data["mass_tonnes"]) if data.get("mass_tonnes") != null else null
	definition.service_mass_tonnes = float(data["service_mass_tonnes"]) if data.get("service_mass_tonnes") != null else null
	definition.adhesive_mass_tonnes = float(data["adhesive_mass_tonnes"]) if data.get("adhesive_mass_tonnes") != null else null
	definition.braked_mass_tonnes = float(data["braked_mass_tonnes"]) if data.get("braked_mass_tonnes") != null else null
	definition.motor_power_kw = float(data["motor_power_kw"]) if data.get("motor_power_kw") != null else null
	definition.tractive_effort_kn = float(data["tractive_effort_kn"]) if data.get("tractive_effort_kn") != null else null
	definition.purchase_price = int(data["purchase_price"]) if data.get("purchase_price") != null else null
	definition.usable_infr = UsableInfrType.of_dict(data["usable_infr"])
	if data.has("capacity"):
		definition.capacity = GoodsCapacity.of_json(data["capacity"])

static func _is_valid(data: Dictionary, road_vehicle: bool = false) -> bool:
	var motor_type: Variant = data.get("motor_type", "UNKNOWN")
	if not motor_type is String or not GameEnums.MotorType.has(motor_type):
		push_error("Vehicle %s has an invalid motor_type" % data.get("key", ""))
		return false
	if not data.get("has_motor", false) and motor_type != "UNKNOWN":
		push_error("Unpowered vehicle %s cannot specify a motor_type" % data.get("key", ""))
		return false
	var price: Variant = data.get("purchase_price")
	if price != null and (not _is_number(price) or not is_finite(float(price)) \
			or price <= 0 or int(price) != price):
		push_error("Vehicle %s requires a positive integer purchase price or null" % data.get("key", ""))
		return false
	for field: String in ["key", "display_name", "model_scene_path"]:
		if not data.get(field) is String or data[field].is_empty():
			push_error("Vehicle definition requires a nonempty %s" % field)
			return false
	if not (road_vehicle and data.get("max_speed_kmh") == null):
		if not _is_number(data.get("max_speed_kmh")) or not is_finite(float(data["max_speed_kmh"])) \
				or data["max_speed_kmh"] <= 0 or int(data["max_speed_kmh"]) != data["max_speed_kmh"]:
			push_error("Vehicle %s requires a positive integer speed" % data["key"])
			return false
	# Road scenes can supply the dimensions. Older road catalogs still accept a length.
	if not road_vehicle or data.has("length_metres"):
		var length: Variant = data.get("length_metres")
		if not _is_number(length) or not is_finite(float(length)) or length <= 0:
			push_error("Vehicle %s requires a positive length" % data["key"])
			return false
	## Zero is meaningful for power (unpowered) and braked mass (unbraked); a zero mass or effort is not.
	for field: String in ["mass_tonnes", "service_mass_tonnes", "adhesive_mass_tonnes", "braked_mass_tonnes",
			"motor_power_kw", "tractive_effort_kn"]:
		var value: Variant = data.get(field)
		if value != null and (not _is_number(value) or not is_finite(float(value)) \
				or value < 0 or (field not in ["motor_power_kw", "braked_mass_tonnes"] and value == 0)):
			push_error("Vehicle %s has an invalid %s" % [data["key"], field])
			return false
	## Fuel and water only ever add weight, and driven axles carry part of the vehicle, never more.
	var empty_mass: Variant = data.get("mass_tonnes")
	var service_mass: Variant = data.get("service_mass_tonnes")
	if empty_mass != null and service_mass != null and service_mass < empty_mass:
		push_error("Vehicle %s has a service mass below its empty mass" % data["key"])
		return false
	var adhesive_mass: Variant = data.get("adhesive_mass_tonnes")
	var running_mass: Variant = service_mass if service_mass != null else empty_mass
	if adhesive_mass != null and running_mass != null and adhesive_mass > running_mass:
		push_error("Vehicle %s has more adhesive mass than it weighs" % data["key"])
		return false
	if not data.get("has_motor") is bool:
		return false
	var infrastructure: Variant = data.get("usable_infr")
	if not infrastructure is Dictionary or not infrastructure.get("domain") is String \
			or not EnumInfrDomain.is_valid(infrastructure["domain"]) \
			or not infrastructure.get("subtype", "") is String:
		push_error("Vehicle %s has an invalid infrastructure definition" % data["key"])
		return false
	if data.has("capacity"):
		var capacity: Variant = data["capacity"]
		if not capacity is Dictionary or not capacity.get("cat") is String \
				or not GoodsType.ResourceCategory.has(capacity["cat"]) \
				or not _is_number(capacity.get("amount")) or capacity["amount"] < 0 \
				or int(capacity["amount"]) != capacity["amount"]:
			push_error("Vehicle %s has an invalid capacity" % data["key"])
			return false
	return true

static func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT
