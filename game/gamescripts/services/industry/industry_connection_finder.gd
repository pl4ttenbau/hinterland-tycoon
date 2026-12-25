@icon("res://assets/icons/icon_industry_connection_finder_white.svg")
## Finds the possible sources and targets of an industry from the recipes: who makes what it needs, and who needs
## what it makes; or all such pairs of the map at once (all_between()). Without a limit on distance: the maps are small,
## and the only buyer of a good may be the far one.
##
## Worked out when asked instead of being kept in IndustryData: mines come and go during the game, and industries
## holding each other would never be freed.
class_name IndustryConnectionFinder extends RefCounted


## Who could deliver to `industry`, nearest first: one entry per partner and good. `all` are the industries to search.
static func sources_of(industry: IndustryData, all: Array[IndustryData]) -> Array[PossibleIndustryConnection]:
	return _find(PossibleIndustryConnection.Direction.FROM, industry, all)


## Where `industry` could deliver to, nearest first: one entry per partner and good.
static func targets_of(industry: IndustryData, all: Array[IndustryData]) -> Array[PossibleIndustryConnection]:
	return _find(PossibleIndustryConnection.Direction.TO, industry, all)


## Every pair of a producer and a taker of the same good, seen from the producer, with how much of the good waits there:
## the most first, then the nearest. Takes the buildings, as those know the stock.
##
## Two industries at the same station share its storage: there is nothing to carry between them, so such a pair is
## left out.
##
## There can be some 250 pairs, asked for again every few seconds, so the takers are sorted by good first instead of
## comparing every industry with every other.
static func all_between(views: Array[Industry3D]) -> Array[PossibleIndustryConnection]:
	var usable: Array[Industry3D] = []
	usable.assign(views.filter(func(view: Variant) -> bool:
		return is_instance_valid(view) and view.industry != null and view.industry.ind_type != null))
	# Good → who needs it.
	var takers: Dictionary[StringName, Array] = {}
	for view: Industry3D in usable:
		for good: StringName in _needs(view.industry.ind_type):
			takers.get_or_add(good, []).append(view)

	var found: Array[PossibleIndustryConnection] = []
	for maker: Industry3D in usable:
		var stock: GoodsInventory = maker.get_inventory()
		for good: StringName in _makes(maker.industry.ind_type):
			for taker: Industry3D in takers.get(good, []):
				if taker == maker or (stock != null and taker.get_inventory() == stock):
					continue
				var connection := _connect(PossibleIndustryConnection.Direction.TO, good, maker.industry, taker.industry,
					_needs(taker.industry.ind_type)[good])
				connection.waiting = stock.get_amount(good) if stock != null else 0.0
				found.append(connection)
	found.sort_custom(_most_waiting_first)
	return found


## Ends with the numbers of the industries, so that the order is always the same.
static func _most_waiting_first(a: PossibleIndustryConnection, b: PossibleIndustryConnection) -> bool:
	if a.waiting != b.waiting:
		return a.waiting > b.waiting
	if a.distance_km != b.distance_km:
		return a.distance_km < b.distance_km
	if a.good != b.good:
		return String(a.good) < String(b.good)
	if a.industry != b.industry:
		return a.industry.num < b.industry.num
	return a.partner.num < b.partner.num


static func _find(direction: PossibleIndustryConnection.Direction, industry: IndustryData,
		all: Array[IndustryData]) -> Array[PossibleIndustryConnection]:
	var found: Array[PossibleIndustryConnection] = []
	if industry == null or industry.ind_type == null:
		return found
	for partner: IndustryData in all:
		if partner == null or partner == industry or partner.ind_type == null:
			continue
		var is_source: bool = direction == PossibleIndustryConnection.Direction.FROM
		var maker: IndustryData = partner if is_source else industry
		var taker: IndustryData = industry if is_source else partner
		var goods: Dictionary[StringName, bool] = _shared_goods(maker.ind_type, taker.ind_type)
		for good: StringName in goods:
			found.append(_connect(direction, good, industry, partner, goods[good]))
	found.sort_custom(func(a: PossibleIndustryConnection, b: PossibleIndustryConnection) -> bool:
		# At the same distance (several goods of one partner) by good, so the order never changes.
		return a.distance_km < b.distance_km if a.distance_km != b.distance_km else String(a.good) < String(b.good))
	return found


static func _connect(direction: PossibleIndustryConnection.Direction, good: StringName, industry: IndustryData,
		partner: IndustryData, optional: bool) -> PossibleIndustryConnection:
	return PossibleIndustryConnection.new(direction, good, industry, partner,
		MapDistance.km_between(industry.pos, partner.pos), optional)


## What `maker` makes and `taker` needs: good → whether it is only optional for the taker.
static func _shared_goods(maker: IndustryType, taker: IndustryType) -> Dictionary[StringName, bool]:
	var needed: Dictionary[StringName, bool] = _needs(taker)
	var shared: Dictionary[StringName, bool] = {}
	for good: StringName in _makes(maker):
		if needed.has(good):
			shared[good] = needed[good]
	return shared


## The goods it makes, each once.
static func _makes(type: IndustryType) -> Array[StringName]:
	var goods: Array[StringName] = []
	for output: TransformedGood in type.produces:
		var good := StringName(output.res_key)
		if not goods.has(good):
			goods.append(good)
	return goods


## The goods it needs → whether it can do without. A good that is both required and a boost counts as required.
static func _needs(type: IndustryType) -> Dictionary[StringName, bool]:
	var goods: Dictionary[StringName, bool] = {}
	for input: TransformedGood in type.requires:
		var good := StringName(input.res_key)
		goods[good] = input.is_boost() and goods.get(good, true)
	return goods
