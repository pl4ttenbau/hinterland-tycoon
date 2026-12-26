## One trip an industry could make with a rented truck of its own: which good, how much, where to, with which truck, and
## what it costs and earns. Only a plan: IndustryTruckPlanner works it out, and nothing has moved or been paid yet.
class_name IndustryTruckTrip extends RefCounted

## The buildings rather than their data, as those know the stock.
var sender: Industry3D
var target: Industry3D
var good: StringName
## In units; always a full truck.
var amount: float
var truck: RoadVehicleTypeData
## The way there, from the sender's road exit to the target's (RoadPathfinder.find_path()).
var road: Array[RoadNode] = []
## Along the road, in kilometres of the game world (1000 metres = 1 km, as in MapDistance).
var road_km: float
## What the sender pays for the truck, in DM.
var rent: float
## What the target would pay now, in DM. What it really pays is up to the price on arrival (IndustryPrices).
var earnings: float
