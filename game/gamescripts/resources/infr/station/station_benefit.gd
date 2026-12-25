## What one building does for its station: passengers wait longer there, and more of them, or more cargo, find room.
## InterchangeData adds up the benefits of all its buildings.
@icon("res://assets/icons/icon_station_white.png")
class_name StationBenefit extends Resource

## Added to the time passengers wait on average before they give up, in seconds of world time
## (GameConstants.PASSENGER_PATIENCE_SECONDS is what they wait without any building).
@export_range(0.0, 3600.0, 10.0, "or_greater", "suffix:s") var patience_seconds: float = 0.0
## Room for this many more waiting passengers.
@export_range(0.0, 500.0, 1.0, "or_greater") var passenger_room: float = 0.0
## Room for this many more units of cargo.
@export_range(0.0, 500.0, 1.0, "or_greater") var cargo_room: float = 0.0


static func of(_patience_seconds: float, _passenger_room: float, _cargo_room: float) -> StationBenefit:
	var benefit := StationBenefit.new()
	benefit.patience_seconds = _patience_seconds
	benefit.passenger_room = _passenger_room
	benefit.cargo_room = _cargo_room
	return benefit
