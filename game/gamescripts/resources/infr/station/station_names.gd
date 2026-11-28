## How a station is named in the GUI: town first, then the station, "Wernigerode-HBF",
## "Rübeland-Kleiner Stein", "Stralsund-Knieper". Most station names are short suffixes ("HBF", "Bhf",
## "Ort") that only mean something with their town, and the town first keeps lists grouped by town.
##
## The one place this format lives: AbstractStation.get_display_name(), InterchangeData.display_name()
## and every list, title and picker go through full(). The 3D station signs keep the plain station
## name, like a real sign on the platform.
class_name StationNames extends RefCounted

## Between town and station.
const SEPARATOR: String = "-"

## "Town-Station". Just the station when the town is unknown or the station is named after it
## already ("Anklam" in Anklam, "Anklam HBF" in Anklam); just the town when the station has no name.
static func full(town: String, station: String) -> String:
	var town_name: String = town.strip_edges()
	var station_name: String = station.strip_edges()
	if station_name.is_empty():
		return town_name if not town_name.is_empty() else "Station"
	if town_name.is_empty() or station_name.to_lower().begins_with(town_name.to_lower()):
		return station_name
	return "%s%s%s" % [town_name, SEPARATOR, station_name]
