## One vehicle of the train being composed, seen from the side; a locomotive with its tender, which can't be separated.
## The TrainCompositionDialog puts them end to end, so together they look like the train.
##
## It is a toggle button: a click selects the vehicle, and the buttons in the dialog's heading act on the selected one.
## Buttons on the vehicle itself would be wider than the short wagons and tear gaps into the train.
class_name TrainCompositionVehicle extends Button

const SCENE_PATH: String = "res://scenes/ui/dialogs/train_composition/train_vehicle.tscn"
## The side views are shown at half their size: large enough to recognise, and scaled down cleanly.
const PICTURE_SCALE: float = 0.5
## Height and pixels per metre of a side view as shown, for vehicles that have none yet (see side_view_studio.gd).
const HEIGHT: float = 120.0
const PIXELS_PER_METRE: float = 24.0

var train_veh: TrainVehicleDto


static func create(_train_veh: TrainVehicleDto) -> TrainCompositionVehicle:
	var vehicle := (load(SCENE_PATH) as PackedScene).instantiate() as TrainCompositionVehicle
	vehicle.train_veh = _train_veh
	return vehicle


func _ready() -> void:
	var type: VehicleTypeData = train_veh.veh_type_obj
	tooltip_text = type.display_name
	%Pictures.add_child(_picture_of(type))
	var rail := type as RailVehicleTypeData
	if rail != null and not rail.mandatory_tender_key.is_empty() and rail.required_tender() != null:
		tooltip_text += " + tender"
		%Pictures.add_child(_picture_of(rail.required_tender()))
	# A button doesn't grow with its children.
	custom_minimum_size = (%Pictures as Control).get_combined_minimum_size()


## The side view, or the name in a space as long as the vehicle.
func _picture_of(type: VehicleTypeData) -> Control:
	var path: String = (type as RailVehicleTypeData).get_side_view_path() if type is RailVehicleTypeData else ""
	if ResourceLoader.exists(path):
		var picture := TextureRect.new()
		picture.texture = load(path)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.custom_minimum_size = picture.texture.get_size() * PICTURE_SCALE
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return picture
	var label := Label.new()
	label.text = type.display_name
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.clip_text = true
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.custom_minimum_size = Vector2(type.length_metres * PIXELS_PER_METRE, HEIGHT)
	return label
