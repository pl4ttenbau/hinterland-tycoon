## The words for what a vehicle does at a stop, shared by the stop service dialog ("Auto would
## do: …") and the route points list (point_row()). StopServiceRules decides, this class only
## phrases it, so the rules stay free of wording.
##
## Format: "↓ grains, milk · ↑ lumber · passengers": unloading first, as it runs, then loading, then
## automatic passenger service.
class_name StopServicePresentation extends RefCounted

const UNLOAD_MARK: String = "↓"
const LOAD_MARK: String = "↑"

## What `service` does, or "nothing to do here".
static func summary(service: StopServiceRules.Service, catalog: Dictionary = GameTypes.resource_types) -> String:
	var parts: PackedStringArray = []
	for action: RouteAction in service.actions:
		var names: PackedStringArray = []
		for key: StringName in action.goods:
			var good: BaseGoodsType = catalog.get(key)
			names.append(good.get_display_text().to_lower() if good != null else String(key))
		if names.is_empty():
			continue
		var mark: String = UNLOAD_MARK if action.kind == RouteAction.Kind.UNLOAD else LOAD_MARK
		var text: String = "%s %s" % [mark, ", ".join(names)]
		if not action.passenger_interchange_targets.is_empty():
			var count: int = action.passenger_interchange_targets.size()
			text += " (to %d station%s)" % [count, "" if count == 1 else "s"]
		parts.append(text)
	if service.serve_passengers:
		parts.append("passengers")
	return " · ".join(parts) if not parts.is_empty() else "nothing to do here"

## What point `index` of `plan` would do on AUTO, whatever its mode now: the dialog shows it so
## the player sees the game's guess before choosing CUSTOM.
static func auto_service(plan: RoutePlan, index: int, stops: Dictionary, capacity: GoodsCapacity) -> StopServiceRules.Service:
	var preview := RoutePlan.new()
	preview.repeat_route = plan.repeat_route
	preview.points = plan.points.duplicate()
	var auto_point: RoutePoint = plan.points[index].duplicate()
	auto_point.service = EnumStopService.AUTO
	preview.points[index] = auto_point
	return StopServiceRules.service_at(preview, index, stops, capacity)

## One row of the route points list: the point's name and, for a stop, its mode and what the vehicle
## does there: "Barth-Bakery · auto: ↑ grains, milk", "Elend-Ort · custom: ↓ lumber",
## "Anklam-HBF · pass through". Other points show their name only.
static func point_row(plan: RoutePlan, index: int, stops: Dictionary, capacity: GoodsCapacity,
		depots: Array[RoadDepotData] = [], markers: RoadMarkerStore = null, rail_markers: RailMarkerStore = null) -> String:
	var point: RoutePoint = plan.points[index]
	var point_name: String = point.display_name(stops, depots, markers, rail_markers)
	if point.kind != RoutePoint.Kind.STOP:
		return point_name
	var mode: String = EnumStopService.title(point.service).to_lower()
	if point.service == EnumStopService.PASS_THROUGH:
		return "%s · %s" % [point_name, mode]
	return "%s · %s: %s" % [point_name, mode, summary(StopServiceRules.service_at(plan, index, stops, capacity))]
