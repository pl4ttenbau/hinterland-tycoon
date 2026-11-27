## Tram purchase at a tram depot. Copied from RoadVehicleSpawnDialog; shares its type preview.
class_name TramVehicleSpawnDialog extends ConfirmDialog

const SCENE_PATH := "res://scenes/ui/dialogs/tram_vehicle_spawn/tram_vehicle_spawn_dialog.tscn"

var depot: TramDepotData
var _types: Array[TramVehicleTypeData] = []

@onready var _description: Label = %DepotDescription
@onready var _list: ItemList = %VehicleList
@onready var _preview: RoadVehicleTypePreview = %VehiclePreview
@onready var _spawn_button: Button = %OkButton

static func create(source_depot: TramDepotData) -> TramVehicleSpawnDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as TramVehicleSpawnDialog
	dialog.depot = source_depot
	return dialog

func _ready() -> void:
	# 1. Wiring. Buy tram (OK) is wired by ConfirmDialog.
	_list.item_selected.connect(_on_vehicle_selected)
	# 2. Content: the depot, then the tram types with the first one selected.
	_description.text = "%s\nThe tram leaves the depot on the right-hand track." % depot.depot_name
	_populate_vehicles()

## The shared catalog also contains trains and road vehicles; only trams appear here.
func _populate_vehicles() -> void:
	if GameTypes.ensure_initialized() == OK:
		for type: VehicleTypeData in GameTypes.vehicle_types:
			if type is TramVehicleTypeData:
				_types.append(type)
				_list.add_item(type.display_name)
	_spawn_button.disabled = _types.is_empty()
	if not _types.is_empty():
		_list.select(0)
		_on_vehicle_selected(0)
	_list.grab_focus()

func _on_vehicle_selected(index: int) -> void:
	_preview.show_type(_types[index])
	clear_status()

## Buys the selected tram at the depot and closes with the new train's number.
## Fails without spending when the company cannot pay or the depot exit is blocked.
func submit() -> String:
	var selected: PackedInt32Array = _list.get_selected_items()
	if selected.is_empty():
		return "Choose a tram."
	if not is_instance_valid(Managers.vehicles):
		return "Tram purchasing is unavailable."
	var tram: Train3D = Managers.vehicles.spawn_tram_at_depot(_types[selected[0]].key, depot)
	if tram == null:
		return Managers.vehicles.last_tram_spawn_error
	close_with(tram.num)
	return ""
