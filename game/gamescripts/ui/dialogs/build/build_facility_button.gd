## Offers one building for stations (StationFacilityCatalog), wherever stops can be built too.
class_name BuildFacilityButton extends BuildOptionButton


func _find_definition() -> BuildableType:
	return StationFacilityCatalog.find(building_key) if BuildTools.available(EnumBuildTool.CREATE_STOP) else null


func preview_details() -> String:
	var facility := _definition as StationFacilityType
	return "%s\n%s" % [super(), facility.describe()] if facility != null else ""
