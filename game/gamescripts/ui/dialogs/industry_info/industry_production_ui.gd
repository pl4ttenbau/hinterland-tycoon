## Industry dialog panel: what one production batch produces, with the stock held.
class_name IndustryProductionUi extends MarginContainer

func show_recipe(recipe: IndustryType, inventory: GoodsInventory, industry: IndustryData = null) -> void:
	InventoryPresentationHelper.fill_recipe_list(%GoodsTable, recipe.produces, inventory, false, "batch", industry)
