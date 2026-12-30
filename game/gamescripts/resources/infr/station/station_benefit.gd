## What one building does for its station: passengers wait longer there, more of them, or more cargo, find room, and its
## platforms reach further, and stops further away can join it. InterchangeData adds up patience and room of all its buildings;
## of the distances only the best counts (StationReach).
@icon("res://assets/icons/icon_station_white.png")
class_name StationBenefit extends Resource

## Added to the time passengers wait on average before they give up, in seconds of world time
## (GameConstants.PASSENGER_PATIENCE_SECONDS is what they wait without any building).
@export_range(0.0, 3600.0, 10.0, "or_greater", "suffix:s") var patience_seconds: float = 0.0
## Room for this many more waiting passengers.
@export_range(0.0, 500.0, 1.0, "or_greater") var passenger_room: float = 0.0
## Room for this many more units of cargo.
@export_range(0.0, 500.0, 1.0, "or_greater") var cargo_room: float = 0.0
## The station's platforms reach homes this much further, in metres (StationReach). Bus stops don't.
@export_range(0.0, 50.0, 1.0, "or_greater", "suffix:m") var passenger_reach: float = 0.0
## The same for industries.
@export_range(0.0, 50.0, 1.0, "or_greater", "suffix:m") var cargo_reach: float = 0.0
## New stops of any kind may be this much further away and still join the station, in metres (StationReach.to_join()).
@export_range(0.0, 50.0, 1.0, "or_greater", "suffix:m") var join_reach: float = 0.0


static func of(_patience_seconds: float, _passenger_room: float, _cargo_room: float,
		_passenger_reach: float = 0.0, _cargo_reach: float = 0.0, _join_reach: float = 0.0) -> StationBenefit:
	var benefit := StationBenefit.new()
	benefit.patience_seconds = _patience_seconds
	benefit.passenger_room = _passenger_room
	benefit.cargo_room = _cargo_room
	benefit.passenger_reach = _passenger_reach
	benefit.cargo_reach = _cargo_reach
	benefit.join_reach = _join_reach
	return benefit
