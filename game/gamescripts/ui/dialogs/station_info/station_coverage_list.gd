## Homes and industries served by the interchange (or the lone stop). The homes are one row with the people
## living in them: that number, not the number of houses, says how many passengers to expect.
class_name StationCoverageList extends ItemList

const HOUSE_ICON := preload("res://assets/icons/icon_house_white.png")
const INDUSTRY_ICON := preload("res://assets/icons/icon_industry_white.png")

func show_coverage(stop: AbstractStation) -> void:
	clear()
	var buildings: StationConnections = stop.interchange.connections if stop.interchange != null else stop.connections
	add_item(homes_label(buildings.houses.size(), buildings.residents()), HOUSE_ICON, false)
	var industries: int = 0
	for connection: StationIndustryConnection in buildings.industries:
		var industry: IndustryData = connection.industry
		if industry != null and industry.ind_type != null:
			var industry_name: String = industry.ind_name if not industry.ind_name.is_empty() else industry.ind_type.name
			add_item(industry_name, INDUSTRY_ICON, false)
			industries += 1
	if industries == 0:
		add_item("No connected industries", INDUSTRY_ICON, false)


## "12 homes · 340 residents", "1 home · 1 resident", or "No connected homes".
static func homes_label(homes: int, residents: int) -> String:
	if homes == 0:
		return "No connected homes"
	return "%d home%s · %d resident%s" % [homes, "" if homes == 1 else "s", residents, "" if residents == 1 else "s"]
