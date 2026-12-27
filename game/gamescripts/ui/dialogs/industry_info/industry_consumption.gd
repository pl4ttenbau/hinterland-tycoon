## Industry dialog panel: what one production batch consumes, with the stock on hand; for a shop what its customers
## buy per day.
class_name IndustryConsumption extends MarginContainer

func show_recipe(recipe: IndustryType, inventory: GoodsInventory, industry: IndustryData = null) -> void:
	InventoryPresentationHelper.fill_recipe_list(%GoodsTable, recipe.requires, inventory, true, "day" if recipe.is_shop() else "batch", industry)
