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

## Goods with a share of the room come first, also those that are missing: "Bread · 4 / 10".
## Passenger batches show the city and station of their destination interchange.
func _refresh() -> void:
	_list.clear()
	if _inventory == null:
		_capacity.text = "Inventory unavailable"
		return
	var caption: String = "Shared stock" if _stop.interchange != null else "Stop stock"
	_capacity.text = "%s · Passengers %s / %s · Cargo %s / %s" % [
		caption,
		InventoryPresentation.quantity(_inventory.used_capacity(true)),
		InventoryPresentation.quantity(_inventory.capacity(true)),
		InventoryPresentation.quantity(_inventory.used_capacity(false)),
		InventoryPresentation.quantity(_inventory.capacity(false)),
	]
	# keys() gives an untyped array, also for a typed dictionary.
	var shared: Array[StringName] = []
	shared.assign(_inventory.shares.keys())
	shared.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for key: StringName in shared:
		_list.add_item("%s · %s / %s" % [String(key).capitalize(), InventoryPresentation.quantity(_inventory.get_amount(key)),
			InventoryPresentation.quantity(_inventory.shares[key])], InventoryPresentation.icon(key), false)
	for passengers: bool in [false, true]:
		for stack: InventoryStack in _inventory.stacks(passengers):
			if _inventory.shares.has(stack.good_key):
				continue
			var label: String = "%s × %s" % [InventoryPresentation.quantity(stack.amount), String(stack.good_key).capitalize()]
			if passengers:
				label += " · %s" % InventoryPresentation.destination(stack.destination_interchange)
			_list.add_item(label, InventoryPresentation.icon(stack.good_key), false)
	if _list.item_count == 0:
		_list.add_item("Empty", null, false)

func _disconnect_inventory() -> void:
	if _inventory != null and _inventory.goods_change.is_connected(_refresh):
		_inventory.goods_change.disconnect(_refresh)

func _exit_tree() -> void:
	_disconnect_inventory()
