## The train composition dialog's catalog: every rail vehicle type that fits the
## depot's track gauge, or only the locomotives or only the wagons of them (shown). Items report
## clicks through SignalBus.dialog_vehicle_selection; the list passes them on as
## selection_changed. The items stand side by side in as many columns as fit.
class_name VehicleListUi extends MarginContainer

## Which vehicles the list offers. LOCOMOTIVES are all with an engine of their own, so railcars too.
enum Show { ALL, LOCOMOTIVES, WAGONS }

const ITEMS_SCENE_PATH = "res://scenes/ui/list/vehicle_list/vehicle_list_item.tscn"

## Least width of an item, in pixels: preview, name and price side by side.
const COLUMN_WIDTH: float = 400.0

signal vehicles_filtered()

@warning_ignore("unused_signal")
signal selection_changed(veh_type_key: String)

@export var all_vehicle_types: Array[VehicleTypeData] = []
@export var filtered: Array[VehicleTypeData] = []

var depot_track: RailTrackData

@export var shown: Show = Show.ALL:
	set(value):
		shown = value
		self.filter()

#region Initialization
func _enter_tree() -> void:
	self.vehicles_filtered.connect(Callable(self, "_on_vehicles_filtered"))
	SignalBus.dialog_vehicle_selection.connect(Callable(self, "_on_vehicle_selected"))

func _ready() -> void:
	resized.connect(_fit_columns)
	_fit_columns()
	if GameTypes.is_initialized:
		self.load_vehicles()
	else:
		SignalBus.all_types_initialized.connect(self.load_vehicles, CONNECT_ONE_SHOT)
	
func load_vehicles():
	self.all_vehicle_types = []
	for veh_type: VehicleTypeData in GameTypes.vehicle_types_dict.values():
		if veh_type is RailVehicleTypeData:
			self.all_vehicle_types.append(veh_type)
	if ! self.all_vehicle_types || self.all_vehicle_types.size() == 0:
		Loggie.error("Cannot load vehicle type list")
		return
	self.filter()

func filter():
	self.filtered = []
	for veh_type: VehicleTypeData in self.all_vehicle_types:
		if veh_type is RailVehicleTypeData and veh_type.is_tender:
			continue
		if depot_track != null and not InfrType.rail_gauges_compatible(depot_track.infr_type_key, veh_type.usable_infr.subtype):
			continue
		if shown != Show.ALL and veh_type.has_motor != (shown == Show.LOCOMOTIVES):
			continue
		self.filtered.append(veh_type)
	self.vehicles_filtered.emit()
#endregion

#region Instantization
func initialize_items():
	self.clear()
	for veh_type: VehicleTypeData in self.filtered:
		self.add_item(self.build_veh_type_item(veh_type))
	# Another filter shows another list, so start at its top.
	(%ItemsContainer.get_parent() as ScrollContainer).scroll_vertical = 0
	
func build_veh_type_item(veh_type: VehicleTypeData) -> VehicleListItemUi:
	var item: VehicleListItemUi = load(ITEMS_SCENE_PATH).instantiate()
	item.veh_type_key = veh_type.key
	item.headline_text = veh_type.display_name
	return item
#endregion

func _fit_columns() -> void:
	(%ItemsContainer as GridContainer).columns = maxi(1, int(size.x / COLUMN_WIDTH))

#region Add & Remove Items
func clear():
	for child in %ItemsContainer.get_children():
		child.free()
		
func add_item(item: VehicleListItemUi):
	item.parent_list = self
	%ItemsContainer.add_child(item)
#endregion

#region Callbacks
func _on_vehicles_filtered():
	Loggie.info("Vehicle types shown: %d of %d" % [self.filtered.size(), self.all_vehicle_types.size()])
	self.initialize_items()

func _on_vehicle_selected(veh_type_key: String):
	self.selection_changed.emit(veh_type_key)
#endregion
