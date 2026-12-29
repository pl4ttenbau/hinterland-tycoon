## Live stock of the interchange (or the lone stop) with its capacity, and the choice to share the room equally among the
## goods needed here (InterchangeData.share_room()).
class_name StationStockView extends VBoxContainer

var _stop: AbstractStation
var _inventory: GoodsInventory

@onready var _capacity: Label = %Capacity
@onready var _list: ItemList = %InventoryList
@onready var _share_room: CheckBox = %ShareRoom

func _ready() -> void:
	_share_room.toggled.connect(_on_share_room_toggled)

func show_inventory(stop: AbstractStation) -> void:
	_disconnect_inventory()
	_stop = stop
	_inventory = stop.get_interchange_inventory()
	if _inventory == null:
		var view: InventoryEntity3D = stop.get_inventory_view()
		if is_instance_valid(view):
			_inventory = view.get_inventory()
	if _inventory != null:
		_inventory.goods_change.connect(_refresh)
	# Nothing to share where no industry needs anything.
	var station: InterchangeData = stop.interchange
	_share_room.visible = station != null and not station.connections.goods_to_share().is_empty()
	_share_room.set_pressed_no_signal(station != null and station.shares_room())
	_refresh()

func _on_share_room_toggled(on: bool) -> void:
	_stop.interchange.share_room(on)
	_refresh()

## The goods needed here come first, also those that are missing, with what the industries pay for one more unit:
## "Bread · 4 / 10 · pays 420 DM (+20 %)" (of a share of the room), or "Bread · 4 · pays 420 DM (+20 %)". Then the rest of
## the stock; what is made here with what it costs: "5 × Boards · wants 210 DM (−16 %)". Good prices are green, bad ones red.
## Passenger batches show the city and station of their destination interchange.
func _refresh() -> void:
	_list.clear()
	if _inventory == null:
		_capacity.text = "Inventory unavailable"
		return
	var caption: String = "Shared stock" if _stop.interchange != null else "Stop stock"
	_capacity.text = "%s · Passengers %s / %s · Cargo %s / %s" % [
		caption,
		InventoryPresentationHelper.quantity(_inventory.used_capacity(true)),
		InventoryPresentationHelper.quantity(_inventory.capacity(true)),
		InventoryPresentationHelper.quantity(_inventory.used_capacity(false)),
		InventoryPresentationHelper.quantity(_inventory.capacity(false)),
	]
	var needed: Array[StringName] = []
	if _stop.interchange != null:
		needed = _stop.interchange.connections.goods_to_share()
	needed.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for key: StringName in needed:
		var amount: String = InventoryPresentationHelper.quantity(_inventory.get_amount(key))
		if _inventory.shares.has(key):
			amount += " / %s" % InventoryPresentationHelper.quantity(_inventory.shares[key])
		var index: int = _list.add_item("%s · %s%s" % [String(key).capitalize(), amount, _price_note(key)], InventoryPresentationHelper.icon(key), false)
		_tint_price(index, key)
	for passengers: bool in [false, true]:
		for stack: InventoryStack in _inventory.stacks(passengers):
			if needed.has(stack.good_key):
				continue
			var label: String = "%s × %s" % [InventoryPresentationHelper.quantity(stack.amount), String(stack.good_key).capitalize()]
			if passengers:
				label += " · %s" % InventoryPresentationHelper.destination(stack.destination_interchange)
			else:
				label += _price_note(stack.good_key)
			var index: int = _list.add_item(label, InventoryPresentationHelper.icon(stack.good_key), false)
			if not passengers:
				_tint_price(index, stack.good_key)
	if _list.item_count == 0:
		_list.add_item("Empty", null, false)

## What one more unit brings here, and what one costs; a good can be both needed and made at the same station.
func _price_note(good: StringName) -> String:
	if _stop.interchange == null:
		return ""
	var note: String = ""
	var paid: float = IndustryPrices.paid_at(_stop.interchange.connections, _inventory, good)
	if paid >= 0.0:
		note += " · pays %s" % InventoryPresentationHelper.price_text(good, paid)
	var wanted: float = IndustryPrices.wanted_at(_stop.interchange.connections, _inventory, good)
	if wanted >= 0.0:
		note += " · wants %s" % InventoryPresentationHelper.price_text(good, wanted)
	return note

## With both prices in one line, a colour could mean either, so it stays as it is.
func _tint_price(index: int, good: StringName) -> void:
	if _stop.interchange == null:
		return
	var paid: float = IndustryPrices.paid_at(_stop.interchange.connections, _inventory, good)
	var wanted: float = IndustryPrices.wanted_at(_stop.interchange.connections, _inventory, good)
	if (paid >= 0.0) != (wanted >= 0.0):
		InventoryPresentationHelper.tint_price(_list, index, good, maxf(paid, wanted), paid >= 0.0)

func _disconnect_inventory() -> void:
	if _inventory != null and _inventory.goods_change.is_connected(_refresh):
		_inventory.goods_change.disconnect(_refresh)

func _exit_tree() -> void:
	_disconnect_inventory()
