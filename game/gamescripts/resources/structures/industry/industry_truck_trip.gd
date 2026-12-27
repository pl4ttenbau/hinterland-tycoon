## One trip an industry could order a rented truck for: which good, how much, where to, with which truck, and what it costs
## and earns. Either the producer sends its goods, or the one who needs them has them fetched (`fetched`). Only a plan: IndustryTruckPlanner works it out, and nothing has moved or been paid yet.
class_name IndustryTruckTrip extends RefCounted

## The buildings rather than their data, as those know the stock.
var sender: Industry3D
var target: Industry3D
## The target ordered the truck and pays the rent, instead of the sender.
var fetched: bool = false
var good: StringName
## In units; always a full truck.
var amount: float
var truck: RoadVehicleTypeData
## The way there, from the sender's road exit to the target's (RoadPathfinder.find_path()).
var road: Array[RoadNode] = []
## Along the road, in kilometres of the game world (1000 metres = 1 km, as in MapDistance).
var road_km: float
## What the truck costs whoever ordered it, in DM.
var rent: float
## What the sender gets for the goods, in DM, paid on arrival. When it sends them itself, this is only what the target would
## pay now; what counts is the price on arrival (IndustryPrices). When they are fetched, it is the price the sender asked at
## its door, agreed when the truck left.
var earnings: float


## Who ordered the truck and pays its rent.
func renter() -> Industry3D:
	return target if fetched else sender
