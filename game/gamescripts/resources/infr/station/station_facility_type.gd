## A building the player can add to a station: a station house, later a goods shed. Listed in
## game/jsondata/station_facilities.json (StationFacilityCatalog).
##
## "Facility", because StationBuilding3D already means the platforms.
class_name StationFacilityType extends BuildableType

## What it does for its station.
@export var benefit: StationBenefit


## The benefit in words, one line each: "Passengers wait 6 min longer".
func describe() -> String:
	var lines: PackedStringArray = []
	if benefit.patience_seconds > 0.0:
		lines.append("Passengers wait %s min longer" % InventoryPresentationHelper.quantity(benefit.patience_seconds / 60.0))
	if benefit.passenger_room > 0.0:
		lines.append("Room for %s more passengers" % InventoryPresentationHelper.quantity(benefit.passenger_room))
	if benefit.cargo_room > 0.0:
		lines.append("Room for %s more units of cargo" % InventoryPresentationHelper.quantity(benefit.cargo_room))
	if benefit.passenger_reach > 0.0:
		lines.append("Platforms reach homes %s m further away" % InventoryPresentationHelper.quantity(benefit.passenger_reach))
	if benefit.cargo_reach > 0.0:
		lines.append("Platforms reach industries %s m further away" % InventoryPresentationHelper.quantity(benefit.cargo_reach))
	if benefit.join_reach > 0.0:
		lines.append("New stops can join from %s m further away" % InventoryPresentationHelper.quantity(benefit.join_reach))
	return "\n".join(lines)


## The same for one row of a list: "+6 min patience · +60 people".
func summary() -> String:
	var parts: PackedStringArray = []
	if benefit.patience_seconds > 0.0:
		parts.append("+%s min patience" % InventoryPresentationHelper.quantity(benefit.patience_seconds / 60.0))
	if benefit.passenger_room > 0.0:
		parts.append("+%s people" % InventoryPresentationHelper.quantity(benefit.passenger_room))
	if benefit.cargo_room > 0.0:
		parts.append("+%s cargo" % InventoryPresentationHelper.quantity(benefit.cargo_room))
	if benefit.passenger_reach > 0.0:
		parts.append("+%s m to homes" % InventoryPresentationHelper.quantity(benefit.passenger_reach))
	if benefit.cargo_reach > 0.0:
		parts.append("+%s m to industries" % InventoryPresentationHelper.quantity(benefit.cargo_reach))
	if benefit.join_reach > 0.0:
		parts.append("+%s m to join" % InventoryPresentationHelper.quantity(benefit.join_reach))
	return " · ".join(parts)
