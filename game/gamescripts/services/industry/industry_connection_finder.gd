## Finds the possible sources and targets of an industry from the recipes: who makes what it needs, and who needs
## what it makes. Nearest first, without a limit on distance: the maps are small, and the only buyer of a good may
## be the far one.
##
## Worked out when asked instead of being kept in IndustryData: mines come and go during the game, and industries
## holding each other would never be freed.
class_name IndustryConnectionFinder extends RefCounted


## Who could deliver to `industry`: one entry per partner and good. `all` are the industries to search.
static func sources_of(industry: IndustryData, all: Array[IndustryData]) -> Array[PossibleIndustryConnection]:
	return _find(PossibleIndustryConnection.Direction.FROM, industry, all)


## Where `industry` could deliver to: one entry per partner and good.
static func targets_of(industry: IndustryData, all: Array[IndustryData]) -> Array[PossibleIndustryConnection]:
	return _find(PossibleIndustryConnection.Direction.TO, industry, all)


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
			found.append(PossibleIndustryConnection.new(direction, good, partner, distance_km(industry, partner), goods[good]))
	found.sort_custom(func(a: PossibleIndustryConnection, b: PossibleIndustryConnection) -> bool:
		# At the same distance (several goods of one partner) by good, so the order never changes.
		return a.distance_km < b.distance_km if a.distance_km != b.distance_km else String(a.good) < String(b.good))
	return found


## What `maker` makes and `taker` needs: good → whether it is only optional for the taker. A good that is both
## required and a boost counts as required.
static func _shared_goods(maker: IndustryType, taker: IndustryType) -> Dictionary[StringName, bool]:
	var made: Dictionary[StringName, bool] = {}
	for output: TransformedGood in maker.produces:
		made[StringName(output.res_key)] = true
	var shared: Dictionary[StringName, bool] = {}
	for input: TransformedGood in taker.requires:
		var key := StringName(input.res_key)
		if made.has(key):
			shared[key] = input.is_boost() and shared.get(key, true)
	return shared


## Straight line on the map between two industries, in real kilometres.
static func distance_km(a: IndustryData, b: IndustryData) -> float:
	return Vector2(a.pos.x, a.pos.z).distance_to(Vector2(b.pos.x, b.pos.z)) / GameConstants.MAP_DISTANCE_SCALE / 1000.0
