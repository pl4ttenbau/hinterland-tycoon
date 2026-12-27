## A table of every industry on the map, one row each: its name, what kind it is, how much it has made, how much
## of that was carried away and by whom, how rich it is and how full its storage is. The IndustriesTab of the WorldDialog shows it.
##
## What an industry makes and needs follows from its type, so it is not repeated here for every one; its own
## window (IndustryDialog) shows it.
##
## "Produced" counts since the map was loaded, all goods together (IndustryData.produced_total), and
## "Transported" is the share of it company vehicles have delivered elsewhere (TransportCredit), "Own trucks" the share
## that left with rented trucks, sent or fetched (PrivateDeliveryService). "Wealth" is its own money, which pays for those trucks:
## the richer, the more often it sends one. "Full" is one
## number for the whole industry, because all its goods share one storage: the station's when it is connected to
## one, else its own. At 100 % it usually has to stop. "Distance" is from where the player is now (MapDistance).
##
## A click on the name opens the industry's window (industry_opened); a click elsewhere selects the row. Redraws
## every REFRESH_SECONDS while shown: stock changes with every batch and delivery.
class_name IndustryList extends DataTable

## Another industry was selected, or the selection was lost (null).
signal industry_selected(view: Industry3D)
## The industry's name was clicked, or its row double-clicked or confirmed with Enter.
signal industry_opened(view: Industry3D)

enum Column { NAME, TYPE, PRODUCED, TRANSPORTED, OWN_TRUCKS, WEALTH, FULL, DISTANCE }

const TITLES: Array[String] = ["Industry", "Type", "Produced", "Transported", "Own trucks", "Wealth", "Full", "Distance"]
const WIDTHS: Array[int] = [190, 120, 100, 120, 110, 110, 70, 100]
const REFRESH_SECONDS: float = TownList.REFRESH_SECONDS
## Shown where there is nothing to say: nothing made yet, or no storage.
const NONE: String = "—"

## The industries to show, as their buildings: those know the stock. Called on every redraw, so industries
## built meanwhile appear. Tests pass their own.
var source: Callable = placed_industries


## Every industry standing on the map.
static func placed_industries() -> Array[Industry3D]:
	return Managers.industries.storage.get_containers() if is_instance_valid(Managers.industries) else ([] as Array[Industry3D])


## Select the row of `industry`, like a click on it.
func select_industry(industry: IndustryData) -> void:
	for view: Industry3D in _entries():
		if view.industry == industry:
			select_entry(view)
			return


func _titles() -> Array[String]:
	return TITLES


func _column_width(column: int) -> int:
	return WIDTHS[column]


func _refresh_seconds() -> float:
	return REFRESH_SECONDS


## Sorted by name, the way people read them.
func _entries() -> Array:
	var views: Array = source.call().filter(func(view: Variant) -> bool:
		return is_instance_valid(view) and view.industry != null and view.industry.ind_type != null)
	views.sort_custom(func(a: Industry3D, b: Industry3D) -> bool:
		return name_of(a.industry).naturalnocasecmp_to(name_of(b.industry)) < 0)
	return views


func _cells(view: Variant) -> PackedStringArray:
	return row(view.industry, view.get_inventory())


func _sort_value(view: Variant, column: int, text: String) -> Variant:
	if text == NONE:
		return text
	match column:
		Column.TRANSPORTED: return view.industry.transported_share()
		Column.OWN_TRUCKS: return view.industry.own_transported_share()
		Column.WEALTH: return view.industry.wealth
		Column.FULL: return fullness(view.get_inventory())
		Column.DISTANCE: return MapDistance.km_from_player(view.industry.pos)
		_: return super(view, column, text)


## Nearest first when sorted by distance.
func _starts_descending(column: int) -> bool:
	return column != Column.DISTANCE and super(column)


## By id: a mine the player built can be removed between two redraws.
func _key_of(view: Variant) -> Variant:
	return view.get_instance_id()


func _entry_of(id: Variant) -> Variant:
	return instance_from_id(id) if is_instance_id_valid(id) else null


func _is_link(_view: Variant, column: int) -> bool:
	return column == Column.NAME


func _on_link_clicked(view: Variant, _column: int) -> void:
	industry_opened.emit(view)


func _on_entry_selected(view: Variant) -> void:
	industry_selected.emit(view)


func _on_entry_activated(view: Variant) -> void:
	if view != null:
		industry_opened.emit(view)


## The cells of `industry`'s row with `inventory` as its storage: "Altenpleen Farm", "Farm", "320", "35 %", "10 %",
## "DM 1,800", "95 %", "2.1 km".
static func row(industry: IndustryData, inventory: GoodsInventory) -> PackedStringArray:
	return PackedStringArray([
		name_of(industry),
		industry.ind_type.name,
		str(roundi(industry.produced_total)) if not industry.ind_type.produces.is_empty() else NONE,
		percent(industry.transported_share()),
		percent(industry.own_transported_share()),
		CompanyData.format_cash(roundf(industry.wealth)).trim_suffix(".00"),
		percent(fullness(inventory)),
		MapDistance.text(MapDistance.km_from_player(industry.pos)),
	])


## "35 %", or a dash for a negative share (nothing to say).
static func percent(share: float) -> String:
	return "%d %%" % roundi(share * 100.0) if share >= 0.0 else NONE


## The industry's own name, or its type for one without.
static func name_of(industry: IndustryData) -> String:
	return industry.ind_name if not industry.ind_name.is_empty() else industry.ind_type.name


## How full the storage is with cargo, 1.0 = full; -1 without a storage.
static func fullness(inventory: GoodsInventory) -> float:
	if inventory == null or inventory.capacity() <= 0.0:
		return -1.0
	return inventory.used_capacity() / inventory.capacity()
