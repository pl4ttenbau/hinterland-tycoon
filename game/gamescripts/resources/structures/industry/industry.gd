@icon("res://assets/icons/icon_industry_white.png")
class_name IndustryData extends GameEntityData

@export var pos: Vector3
@export var ind_type: IndustryType
@export var ind_name: String:
	set(value):
		ind_name = value
		as_owner.owner_name = value
## Player-built mines draw from these shared deposit cells.
@export_storage var mine_reserves: Array[MineralReserve] = []

## Assigned from the town centers on this map when the industry is placed.
var closest_town: TownData

## Held weakly: the station's StationConnections owns the entry, and the entry
## holds this industry, so a strong reference would form a cycle.
var station_connection: StationIndustryConnection:
	set(value): _station_connection = weakref(value) if value != null else null
	get(): return _station_connection.get_ref() if _station_connection != null else null
var _station_connection: WeakRef = null
@export_storage var road_exit: RoadNode

static var _last_ind_num: int = 0

#region Wealth
## What every industry has at the start, in DM: enough for a first rented truck before anyone has moved its goods.
const STARTING_WEALTH: float = 1_000.0
## What a shop has instead: filling every shelf once costs about 22,000 DM.
const STARTING_WEALTH_OF_SHOPS: float = 30_000.0

## The industry as an owner, of the trucks it rents, with its money.
@export_storage var as_owner: OwnerData = OwnerData.of(EnumOwnerKind.INDUSTRY, "", STARTING_WEALTH)
## The money of as_owner, in DM. It earns when the company loads goods it made (GoodsTrade), a neighbour at its
## station uses some, its own trucks sell some elsewhere, or when residents buy in it (IndustryProduction), and pays the rent for its own trucks
## (IndustryTruckRun). Shops also pay for their goods (pay()). Not to be confused with TownData.wealth.
var wealth: float:
	set(value): as_owner.money = value
	get(): return as_owner.money


## Whether it can only buy what it has money for. So far only shops: many factories turn a lot of goods into few and would
## soon be broke.
func pays_from_account() -> bool:
	return ind_type != null and ind_type.is_shop()


## Pay for goods. Never more than it has; what it can afford is up to IndustryPrices.affordable().
func pay(amount: float) -> void:
	if pays_from_account():
		as_owner.spend(clampf(amount, 0.0, maxf(0.0, as_owner.money)))
## Who the industry belongs to, like VehicleData.owned_by. Not the same as as_owner: that is the industry owning things,
## this is someone owning the industry. At first every industry is its own, also a mine the player has built.
## Its money and trucks stay its own whoever owns it.
@export_storage var owned_by: OwnerData = as_owner
#endregion

## How long it has waited for each good it needs, and for someone to fetch what it makes. Moves the prices (GoodsPrice).
var waiting := GoodsWaiting.new()
## Shops only: what they sold in the last day.
var sales := ShopSales.new()


## How much of `good` in its storage `stock` it can use. Shops sell only their own goods, so what the shop next door has
## bought isn't there for them. Factories at one station share.
func usable_stock(stock: GoodsInventory, good: StringName) -> float:
	if ind_type != null and ind_type.is_shop():
		return stock.amount_for(good, as_owner)
	return stock.stack_amount(good)

#region Statistics
## Everything this industry has made since the map was loaded, all goods added together, in units. The
## Industries tab of the WorldDialog shows these numbers.
var produced_total: float = 0.0
## How much of that company vehicles have delivered somewhere else.
var transported_total: float = 0.0
## How much its own rented trucks have delivered (IndustryTruckRun). Not part of transported_total, the player's share.
var own_transported_total: float = 0.0


## A batch is finished (IndustryProduction).
func record_production(amount: float) -> void:
	produced_total += amount


## Goods made here were delivered elsewhere (TransportCredit). Never counts more than was made: a station can also
## pass on the same good from another place. Returns how much of `amount` counted.
func record_transport(amount: float) -> float:
	var counted: float = clampf(amount, 0.0, _not_transported())
	transported_total += counted
	return counted


## Its own truck delivered goods made here. Both kinds together never count more than was made.
func record_own_transport(amount: float) -> void:
	own_transported_total += clampf(amount, 0.0, _not_transported())


func _not_transported() -> float:
	return maxf(0.0, produced_total - transported_total - own_transported_total)


## The share of its production that was delivered elsewhere, 1.0 = all; -1 while it has made nothing.
func transported_share() -> float:
	return transported_total / produced_total if produced_total > 0.0 else -1.0


## The share its own rented trucks delivered, counted like transported_share().
func own_transported_share() -> float:
	return own_transported_total / produced_total if produced_total > 0.0 else -1.0
#endregion

#region Scene Callbacks
func _init(_ind_type_str: String, _pos: Vector3, site_recipe: IndustryType = null):
	super(EnumEntityType.INDUSTRY)
	self.ind_type = site_recipe if site_recipe != null else self._get_ind_type_by_str(_ind_type_str)
	if self.ind_type != null:
		# Map-authored sites get the same mix when the map is reopened. Runtime sites
		# use the same path, and the resolved recipe is held by this industry's data.
		var site_seed: int = hash("%s|%s|%.3f|%.3f" % [GlobalState.selected_map_name, self.ind_type.key, _pos.x, _pos.z])
		self.ind_type = self.ind_type.recipe_for_site(site_seed)
		self.ind_name = self.ind_type.name
		if self.ind_type.is_shop():
			self.wealth = STARTING_WEALTH_OF_SHOPS
	self.pos = _pos
	self._autoregister()

func _autoregister():
	# assign num when not done before
	if !self.num: 
		IndustryData._last_ind_num += 1
		self.num = IndustryData._last_ind_num
	# add to storage & global state
	Managers.industries.storage.add(self)
#endregion

func _get_ind_type_by_str(ind_type_key: String) -> IndustryType:
	return GameTypes.get_ind_type(ind_type_key)
	
static func get_by_num(ind_num: int) -> IndustryData:
	for industry: IndustryData in GlobalState.industries:
		if industry.num == ind_num: return industry
	return null

#region Mapping from other classes
static func from_dict(ind_data: Dictionary) -> IndustryData:
	var dict_num: int = ind_data.get("num", null)
	var dict_pos: Vector3 = arr_to_vec3(ind_data.get("pos"))
	var ind_obj := IndustryData.new(ind_data.get("industryType"), dict_pos)
	ind_obj.num = dict_num
	SignalBus.industry_loaded.emit(ind_obj)
	return ind_obj
	
static func from_placeholder(placeholder: IndustryPlaceholder) -> IndustryData:
	var ind_obj := IndustryData.new(placeholder.type_key, placeholder.global_position)
	if placeholder.ind_name:
		ind_obj.ind_name = placeholder.ind_name
	return ind_obj
#endregion

#region Getters
static func arr_to_vec3(float_arr: Array) -> Vector3:
	return Vector3(float_arr[0], float_arr[1], float_arr[2])
