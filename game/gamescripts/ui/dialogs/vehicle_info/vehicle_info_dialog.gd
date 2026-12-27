## Opened by clicking a vehicle that isn't the player's (PlayerControl.click_vehicle()), who can't get in: whose it is,
## what it carries and, for an industry's rented truck, where it is going.
##
## The world goes on meanwhile, so the rows follow the vehicle, and the dialog closes when it disappears.
class_name VehicleInfoDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/vehicle_info/vehicle_info_dialog.tscn"
const REFRESH_SECONDS: float = 0.5

## A RoadVehicle3D or a Train3D. Untyped, as it may be freed while the dialog is open.
var vehicle
var _until_refresh: float = REFRESH_SECONDS


static func create(shown: Node3D) -> VehicleInfoDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as VehicleInfoDialog
	dialog.vehicle = shown
	return dialog


func _ready() -> void:
	%CancelButton.grab_focus()
	refresh()


func _process(delta: float) -> void:
	_until_refresh -= delta
	if _until_refresh <= 0.0:
		_until_refresh = REFRESH_SECONDS
		refresh()


func refresh() -> void:
	if not is_instance_valid(vehicle) or vehicle.is_queued_for_deletion():
		close_all()
		return
	title_text = StopEraser.vehicle_name(vehicle)
	%VehicleOwner.text = owner_text(vehicle.owned_by)
	%Load.text = load_text(vehicle.get_inventory())
	var run: IndustryTruckRun = IndustryTruckRun.of_truck(vehicle)
	%Heading.visible = run != null
	%HeadingLabel.visible = run != null
	if run != null:
		%Heading.text = run.heading()


static func owner_text(whose: OwnerData) -> String:
	return whose.owner_name if whose != null else "Nobody"


## "12 Boards, 3 Passengers", or "Nothing".
static func load_text(inventory: GoodsInventory) -> String:
	if inventory == null:
		return "Nothing"
	# Added up per good: passengers have a stack for each destination.
	var amounts: Dictionary[StringName, float] = {}
	for stack: InventoryStack in inventory.stacks(false) + inventory.stacks(true):
		amounts[stack.good_key] = amounts.get(stack.good_key, 0.0) + stack.amount
	var parts: PackedStringArray = []
	for key: StringName in amounts:
		if amounts[key] > 0.0:
			var good: GoodsType = GameTypes.resource_types.get(key)
			parts.append("%s %s" % [InventoryPresentationHelper.quantity(amounts[key]), good.get_display_text() if good != null else String(key)])
	return ", ".join(parts) if not parts.is_empty() else "Nothing"
