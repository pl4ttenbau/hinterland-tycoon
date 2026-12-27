## Opened by clicking an industry: headed with its name, below that its type, the stop or
## interchange it trades through, what it produces and consumes per batch with the current
## stock, and for mines the reserves left in the deposit. For shops: how many customers they have, what
## those buy per day, the shop's money and what it earned in the last day (ShopSales).
## Each good with its price at the moment (IndustryPrices). Stock and reserves
## update live while the dialog is open.
class_name IndustryDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/industry_dialog/industry_dialog.tscn"

var industry_view: Industry3D
var _recipe: IndustryType
## The stock both recipe tables read; the same one the production cycle uses.
var _inventory: GoodsInventory
## Mines only: the deposit cells this mine draws from. Empty for other industries.
var _reserves: Array[MineralReserve] = []


## The dialog for `shown`, ready to open (Industry3D.on_click()).
static func create(shown: Industry3D) -> IndustryDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as IndustryDialog
	dialog.industry_view = shown
	return dialog


func _ready() -> void:
	# The clicked industry may be gone, or not fully loaded, by the time this opens.
	if not is_instance_valid(industry_view) or industry_view.industry == null or industry_view.industry.ind_type == null:
		close_all()
		return

	var industry: IndustryData = industry_view.industry
	_recipe = industry.ind_type
	_inventory = industry_view.get_inventory()
	_reserves = industry.mine_reserves
	# Reserves have no change signal, so mines poll them every frame.
	%MineReserves.visible = not _reserves.is_empty()
	set_process(not _reserves.is_empty())
	# The dialog is about this one industry, so its name is the title. Unnamed ones go by their type.
	title_text = industry.ind_name if not industry.ind_name.is_empty() else _recipe.name
	%TypeLabel.text = _recipe.name
	%TypeLabel.visible = title_text != _recipe.name
	if _recipe.is_shop():
		var customers: int = PopulationConsumptionManager.customers_of(industry, GlobalState.res_bld_containers, GlobalState.industries)
		%TypeLabel.text = "%s · %d %s" % [_recipe.name, customers, "customer" if customers == 1 else "customers"]
		%TypeLabel.visible = true
		_recipe = _recipe.sales_recipe(customers, 1.0)
	%IndustryStationList.industry = industry
	%CancelButton.grab_focus()

	# Both recipe tables read the same stock as the production cycle.
	if _inventory != null:
		_inventory.goods_change.connect(_refresh_recipe)
	_refresh_recipe()
	%ShopMoney.visible = industry.ind_type.is_shop()
	if not _reserves.is_empty():
		_refresh_reserves()

func _process(_delta: float) -> void:
	# A nearby mine may drain shared cells into a different inventory.
	_refresh_reserves()

func _refresh_reserves() -> void:
	var remaining: float = MineralReserve.total(_reserves)
	%MineReserves.text = "Deposit worked out" if remaining <= 0.0 else "Remaining reserves · %s units" % DecimalStringHelper.fixed(remaining, 2)

func _refresh_recipe() -> void:
	%IndustryProduction.show_recipe(_recipe, _inventory, industry_view.industry)
	%IndustryConsumption.show_recipe(_recipe, _inventory, industry_view.industry)
	if industry_view.industry.ind_type.is_shop():
		_refresh_money()

## Whatever a shop earns or pays for goods changes its stock too, so this follows the stock.
func _refresh_money() -> void:
	var shop: IndustryData = industry_view.industry
	var now: float = GoodsWaiting.now_minutes()
	%ShopMoney.text = "Money: %s · sold for %s in the last day, earned %s" % [
		DecimalStringHelper.money(shop.wealth),
		DecimalStringHelper.money(shop.sales.income(now)),
		DecimalStringHelper.money(shop.sales.earned(now)),
	]

func _exit_tree() -> void:
	if _inventory != null and _inventory.goods_change.is_connected(_refresh_recipe):
		_inventory.goods_change.disconnect(_refresh_recipe)
	super()
