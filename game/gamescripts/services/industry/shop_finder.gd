@icon("res://assets/icons/icon_industry_white.png")
## Which shop the people in a house go to: the nearest one of a kind (EnumShopKind) whose radius reaches the house
## (IndustryType.shop_radius). Towns don't matter, so one shop can serve two towns that touch, and a village can use
## the shop of the next one.
##
## One shop of each kind per house, so nobody is counted as a customer twice, and a new shop takes customers from the
## old one. A big store reaches further, but a small store that is nearer wins.
##
## Worked out when asked instead of being kept in the house, like IndustryConnectionFinder: industries come and go
## during the game.
class_name ShopFinder extends RefCounted


## The shop of `kind` for a house at `place`, out of the industries in `all`; null when none reaches it. Of two at the same
## distance the one with the lower number, so that the answer never changes.
static func nearest(place: Vector3, kind: StringName, all: Array[IndustryData]) -> IndustryData:
	if not place.is_finite():
		return null
	var found: IndustryData = null
	var found_metres: float = INF
	for industry: IndustryData in all:
		if industry == null or industry.ind_type == null or not industry.ind_type.is_shop() or industry.ind_type.shop_kind != kind:
			continue
		var metres: float = metres_between(place, industry.pos)
		if metres > industry.ind_type.shop_radius:
			continue
		if metres < found_metres or (metres == found_metres and industry.num < found.num):
			found = industry
			found_metres = metres
	return found


## The straight line between two places in world metres, without the height, as in MapDistance.
static func metres_between(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
