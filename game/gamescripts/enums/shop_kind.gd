## Kinds of shops residents buy at (IndustryType.shop_kind, "shop" in industries.json). Each house uses one of each:
## the nearest store and the nearest restaurant (ShopFinder).
class_name EnumShopKind extends RefCounted

## Small and big stores: things to take home.
const STORE: StringName = &"STORE"
const RESTAURANT: StringName = &"RESTAURANT"

const ALL: Array[StringName] = [STORE, RESTAURANT]
