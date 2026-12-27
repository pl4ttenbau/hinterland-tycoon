## What a station offers its passengers and cargo, and the buildings the player added to it, each with what it adds and
## a button to tear it down. Below the stops in the StationInfoDialog.
##
## "Remove" takes two presses like "Remove this stop": the first asks again, the second tears the building down.
class_name StationFacilityList extends VBoxContainer

## The first press on a building's "Remove": the dialog says what will go.
signal removal_asked(facility: StationFacility3D)
## A building was torn down; the station has less room now.
signal facility_removed()

const ROW_SCENE: PackedScene = preload("res://scenes/ui/dialogs/station_info/station_facility_row.tscn")

var _station: InterchangeData
## The building whose "Remove" was pressed once, and its button.
var _asked: StationFacility3D
var _asked_button: Button


## Show the buildings of `station`; null (a stop without a station) shows nothing.
func show_station(station: InterchangeData) -> void:
	_station = station
	cancel_removal()
	for row: Node in %Rows.get_children():
		%Rows.remove_child(row)
		row.queue_free()
	visible = station != null
	if station == null:
		return
	%Totals.text = totals(station)
	var facilities: Array[StationFacility3D] = StationFacilityBuilder.facilities_of(station)
	%Scroll.visible = not facilities.is_empty()
	for facility: StationFacility3D in facilities:
		var row: Node = ROW_SCENE.instantiate()
		(row.get_node("%Caption") as Label).text = "%s · %s" % [facility.type.display_name, facility.type.summary()]
		var button: Button = row.get_node("%Remove")
		button.pressed.connect(_on_remove_pressed.bind(facility, button))
		%Rows.add_child(row)


## "People wait 18 min on average · Room for 90 people and 60 cargo": the station with all its buildings.
static func totals(station: InterchangeData) -> String:
	return "People wait %s min on average · Room for %s people and %s cargo" % [
		InventoryPresentationHelper.quantity(station.patience_seconds() / 60.0),
		InventoryPresentationHelper.quantity(station.inventory.capacity(true)),
		InventoryPresentationHelper.quantity(station.inventory.capacity(false))]


## Forget a first press, e.g. because the player is about to remove something else.
func cancel_removal() -> void:
	if is_instance_valid(_asked_button):
		_asked_button.text = "Remove"
	_asked = null
	_asked_button = null


func _on_remove_pressed(facility: StationFacility3D, button: Button) -> void:
	if not is_instance_valid(facility):
		return
	if _asked != facility:
		cancel_removal()
		_asked = facility
		_asked_button = button
		button.text = "Confirm removal"
		removal_asked.emit(facility)
		return
	StationFacilityBuilder.remove(facility)
	show_station(_station)
	facility_removed.emit()
