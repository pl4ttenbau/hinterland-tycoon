## The kind of road stop (RoadStopTypeCatalog), with its price and reach, and which side of the road it serves.
class_name RoadStopOptions extends VBoxContainer

signal stop_type_changed(type: RoadStopType)
signal direction_changed(direction: Enums.RoadStopDirection)

## The kinds in item order.
var _types: Array[RoadStopType] = []

@onready var _type: OptionButton = %StopType
@onready var _reach: Label = %StopReach
@onready var _side: OptionButton = %RoadSide

func _ready() -> void:
	_type.item_selected.connect(_on_stop_type_item_selected)
	_side.item_selected.connect(_on_road_side_item_selected)

## The visible labels are player-relative. The item IDs still go straight to
## the builder and the road router as stable directions along the road.
func setup(right_direction: int, direction: int) -> void:
	_fill_types()
	var increasing := Enums.RoadStopDirection.ROAD_NODES_INCREASE
	var decreasing := Enums.RoadStopDirection.ROAD_NODES_DECREASE
	var left: int = decreasing if right_direction == increasing else increasing
	_side.add_item("Left", left)
	_side.add_item("Right", right_direction)
	_side.add_item("Both sides", Enums.RoadStopDirection.BOTH_DIRECTIONS)
	_side.select(_side.get_item_index(direction))

## The kind the stop gets, a key of RoadStopTypeCatalog.
func station_type() -> String:
	return _types[_type.selected].key

func direction() -> Enums.RoadStopDirection:
	return _side.get_selected_id() as Enums.RoadStopDirection

func focus() -> void:
	_type.grab_focus()

## All kinds with their prices, the usual one selected.
func _fill_types() -> void:
	_types = RoadStopTypeCatalog.all()
	for type: RoadStopType in _types:
		_type.add_item("%s · %s" % [type.display_name, DecimalStringHelper.money(type.cost)])
	_type.select(_types.find(RoadStopTypeCatalog.get_type(RoadStopTypeCatalog.DEFAULT_KEY)))
	_show_reach()

func _show_reach() -> void:
	_reach.text = _types[_type.selected].describe_reach()

func _on_stop_type_item_selected(index: int) -> void:
	_show_reach()
	stop_type_changed.emit(_types[index])

func _on_road_side_item_selected(_index: int) -> void:
	direction_changed.emit(direction())
