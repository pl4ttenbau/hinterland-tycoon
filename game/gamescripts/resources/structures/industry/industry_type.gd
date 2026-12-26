@tool
@icon("res://assets/icons/icon_industry_white.png")
class_name IndustryType extends Resource

@export var key: String
@export var name: String
@export var building: IndustryBuildingType
@export var workers: int
@export var requires: Array[TransformedGood] = []
@export var produces: Array[TransformedGood] = []
## Optional per-site production. Catalog output amounts are relative weights in the selected mix.
@export var random_output_chances: Dictionary[String, float] = {}
@export var random_output_min: float
@export var random_output_max: float
## What kind of shop this is for the people living around it (EnumShopKind); empty for everything that is no shop.
@export var shop_kind: StringName = &""
## How far people walk to this shop, in world metres. Only used with a shop_kind.
@export var shop_radius: float = 0.0


func _init(_key: String = "", _name: String = "", _building: IndustryBuildingType = null,
		_workers: int = 0, _requires: Array[TransformedGood] = [], _produces: Array[TransformedGood] = []) -> void:
	key = _key
	name = _name
	building = _building
	workers = _workers
	# Copies, so a recipe never shares its row list with the caller (or a default argument).
	requires = _requires.duplicate()
	produces = _produces.duplicate()


## Whether residents buy here (ShopFinder).
func is_shop() -> bool:
	return shop_kind != &""


## Resolve the catalog's possible outputs once, using a seed unique to the site.
## The returned recipe is a separate resource with ordinary fixed output rows.
func recipe_for_site(site_seed: int) -> IndustryType:
	if random_output_chances.is_empty():
		return self
	var rng := RandomNumberGenerator.new()
	rng.seed = site_seed
	var selected: Array[TransformedGood] = []
	for row: TransformedGood in produces:
		if rng.randf() < random_output_chances[row.res_key]:
			selected.append(row)
	# Even when none of the independent rolls succeed, the estate produces something.
	if selected.is_empty():
		selected.append(produces[rng.randi_range(0, produces.size() - 1)])

	var outputs: Array[TransformedGood] = []
	var total_weight: float = 0.0
	for row: TransformedGood in selected:
		var weight: float = row.res_modifier * rng.randf_range(0.5, 1.5)
		outputs.append(TransformedGood.new(row.res_key, weight))
		total_weight += weight
	var capacity: float = rng.randf_range(random_output_min, random_output_max)
	for row: TransformedGood in outputs:
		row.res_modifier *= capacity / total_weight
	return IndustryType.new(key, name, building, workers, requires, outputs)
