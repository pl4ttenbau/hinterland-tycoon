## Definition of a tram vehicle model. Trams run on tram track (EnumInfrDomain.TRAM), never on
## railway track or freely on roads, so they are neither RailVehicleTypeData nor RoadVehicleTypeData:
## the rail depot picker and the road spawn dialog filter on those classes and leave trams out.
## There is no gauge: all tram track is 1000 mm (see TramTrackData).
class_name TramVehicleTypeData extends VehicleTypeData

## A tram is a light railcar, so the rail balance already prices it: motor plus transport capacity.
const PRICING = preload("res://game/jsondata/rail_vehicle_pricing.tres")

func get_purchase_price() -> Variant:
	return purchase_price if purchase_price != null else PRICING.price_for(self)
