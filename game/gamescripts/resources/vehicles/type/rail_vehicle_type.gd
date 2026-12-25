## Rail definitions have their own catalog; road definitions can share VehicleTypeData.
class_name RailVehicleTypeData extends VehicleTypeData

const SCENE_PATH_FORMAT = "res://assets/meshes/vehicles/rail/%s/vehicle_%s.tscn"
const PREVIEW_PATH_FORMAT = "res://assets/meshes/vehicles/rail/%s/preview.png"
## Taken by tools/vehicles/side_views.sh, all at the same scale.
const SIDE_VIEW_PATH_FORMAT = "res://assets/meshes/vehicles/rail/%s/sideview.png"
const PRICING = preload("res://game/jsondata/rail_vehicle_pricing.tres")

## A required tender is spawned immediately behind this locomotive, never selected separately.
@export var mandatory_tender_key: String = ""
@export var is_tender: bool = false

func required_tender() -> RailVehicleTypeData:
	return GameTypes.vehicle_types_dict.get(mandatory_tender_key) as RailVehicleTypeData

func spawn_error() -> String:
	if is_tender:
		return "Tenders can only be spawned with their locomotive."
	if mandatory_tender_key.is_empty():
		return ""
	var tender := required_tender()
	if not has_motor or tender == null or not tender.is_tender or tender.has_motor \
			or not tender.mandatory_tender_key.is_empty() or tender.usable_infr == null \
			or usable_infr == null or tender.usable_infr.subtype != usable_infr.subtype:
		return "%s has no valid matching tender." % display_name
	return ""

func purchase_bundle_price() -> Variant:
	if not spawn_error().is_empty():
		return null
	var price: Variant = get_purchase_price()
	if mandatory_tender_key.is_empty() or price == null:
		return price
	var tender_price: Variant = required_tender().get_purchase_price()
	return int(price) + int(tender_price) if tender_price != null else null

func get_purchase_price() -> Variant:
	return purchase_price if purchase_price != null else PRICING.price_for(self)

func get_mesh_path() -> String:
	return SCENE_PATH_FORMAT % [self.key, self.key]

func get_preview_img_path() -> String:
	return PREVIEW_PATH_FORMAT % self.key

func get_side_view_path() -> String:
	return SIDE_VIEW_PATH_FORMAT % self.key
