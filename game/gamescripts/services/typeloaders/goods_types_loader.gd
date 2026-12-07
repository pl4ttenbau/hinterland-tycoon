@icon("res://assets/icons/icon_good_white.png")
class_name GoodsTypesLoader extends AbstractGameTypeLoader

@export var types_by_key: Dictionary

func load_types() -> Error:
	var definitions: Array[BaseGoodsType] = self.make_types_list()
	var error: Error = validate_keys(definitions)
	if error != OK:
		return error
	GameTypes.resource_types = self.sort_types_by_key(definitions)
	self.loading_finished.emit()
	return OK
	
func make_types_list() -> Array[BaseGoodsType]:
	return [
		# passengers
		BaseGoodsType.new("passenger", BaseGoodsType.ResourceCategory.PASSENGER),
		BaseGoodsType.new("tourist", BaseGoodsType.ResourceCategory.PASSENGER),
		BaseGoodsType.new("soldier", BaseGoodsType.ResourceCategory.PASSENGER),
		# food types
		BaseGoodsType.new("grains", BaseGoodsType.ResourceCategory.AGGREGATE),
		BaseGoodsType.new("beets", BaseGoodsType.ResourceCategory.FREIGHT),
		# Livestock rides as FREIGHT until cattle wagons give it its own category.
		BaseGoodsType.new("livestock", BaseGoodsType.ResourceCategory.FREIGHT),
		BaseGoodsType.new("meat", BaseGoodsType.ResourceCategory.FREIGHT),
		BaseGoodsType.new("milk", BaseGoodsType.ResourceCategory.LIQUID),
		BaseGoodsType.new("bread", BaseGoodsType.ResourceCategory.FREIGHT),
		BaseGoodsType.new("sugar", BaseGoodsType.ResourceCategory.AGGREGATE),
		BaseGoodsType.new("alcohol", BaseGoodsType.ResourceCategory.LIQUID),
		BaseGoodsType.new("fertilizer", BaseGoodsType.ResourceCategory.LIQUID),
		BaseGoodsType.new("fish", BaseGoodsType.ResourceCategory.FREIGHT),
		# construction goods
		BaseGoodsType.new("lumber", BaseGoodsType.ResourceCategory.FREIGHT),
		BaseGoodsType.new("boards", BaseGoodsType.ResourceCategory.FREIGHT),
		BaseGoodsType.new("bricks", BaseGoodsType.ResourceCategory.FREIGHT),
		BaseGoodsType.new("gravel", BaseGoodsType.ResourceCategory.AGGREGATE),
		BaseGoodsType.new("concrete", BaseGoodsType.ResourceCategory.AGGREGATE),
		# liquid goods
		BaseGoodsType.new("oil", BaseGoodsType.ResourceCategory.LIQUID),
		BaseGoodsType.new("chemicals", BaseGoodsType.ResourceCategory.LIQUID),
		# aggregate goods
		BaseGoodsType.new("stone", BaseGoodsType.ResourceCategory.AGGREGATE),
		BaseGoodsType.new("coal", BaseGoodsType.ResourceCategory.AGGREGATE),
		BaseGoodsType.new("ore", BaseGoodsType.ResourceCategory.AGGREGATE),
		BaseGoodsType.new("ingots", BaseGoodsType.ResourceCategory.FREIGHT),
		# smithy goods
		BaseGoodsType.new("weapons", BaseGoodsType.ResourceCategory.FREIGHT),
		BaseGoodsType.new("tools", BaseGoodsType.ResourceCategory.FREIGHT),
		# final & railroad goods
		BaseGoodsType.new("paper", BaseGoodsType.ResourceCategory.FREIGHT),
		BaseGoodsType.new("machines", BaseGoodsType.ResourceCategory.FREIGHT),
		BaseGoodsType.new("rail_tracks", BaseGoodsType.ResourceCategory.FREIGHT),
	]

func make_types() -> Dictionary:
	self.types_by_key = self.sort_types_by_key(self.make_types_list())
	return self.types_by_key
	
func sort_types_by_key(types_list: Array[BaseGoodsType]) -> Dictionary:
	var dict: Dictionary = {}
	for res_type: BaseGoodsType in types_list:
		dict.set(res_type.key, res_type)
	return dict
