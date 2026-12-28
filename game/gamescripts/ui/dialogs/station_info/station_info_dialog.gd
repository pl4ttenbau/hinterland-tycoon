## Name, town and the Stops / Coverage / Inventory / Lines tabs of a clicked stop.
## Each tab is its own scene and fills itself from the stop. Clicking another stop in the Stops tab
## makes it the current stop (show_stop()). Below the stops are the station's buildings (StationFacilityList). While open, the homes the station serves are tinted green
## and its industries orange in the world (CoverageHighlight).
##
## "Remove this stop" erases the clicked stop (StopEraser), and the station with it when it was the
## last one. Two presses: the first says what goes and what is lost and turns the button into
## "Confirm removal", the second erases and closes the dialog. Refused, with the reason, while a route
## visits the stop.
class_name StationInfoDialog extends ModalGameDialog

const SCENE_PATH = "res://scenes/ui/dialogs/station_info/station_info_dialog.tscn"

var stop: AbstractStation
## The first press of "Remove this stop" happened; the next one erases.
var _confirming: bool = false
## Tints the buildings the station serves in the world while the dialog is open.
var _coverage := CoverageHighlight.new()

## The dialog for `shown`, ready to add to the tree. Opened by clicking a stop in the world
## (RailStop3D and BusStop3D, on_click()) or a station on the town screen (TownDialog).
static func create(shown: AbstractStation) -> StationInfoDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as StationInfoDialog
	dialog.stop = shown
	return dialog


func _ready() -> void:
	# 1. Wiring.
	%RemoveStop.pressed.connect(_on_remove_pressed)
	# This tab holds two lists, so its node can't just be called "Stops" like the list in it.
	(%StationTabs as TabContainer).set_tab_title(0, "Stops")
	if stop == null:
		close_all()
		return
	(%Stops as StationStopsList).stop_picked.connect(show_stop)
	(%Facilities as StationFacilityList).removal_asked.connect(_on_facility_removal_asked)
	(%Facilities as StationFacilityList).facility_removed.connect(_on_facility_removed)
	tree_exiting.connect(_coverage.clear)
	# 2. Content. The title is the full name, town included ("Wernigerode-HBF", see StationNames).
	show_stop(stop)
	# 3. Focus.
	%CancelButton.grab_focus()


## Make `shown` the current stop: "This stop" in the Stops tab, the one "Remove this stop" removes.
## Every tab fills itself from it again. A pending removal confirmation was for the previous stop,
## so it is dropped.
func show_stop(shown: AbstractStation) -> void:
	if shown == null:
		return
	stop = shown
	_confirming = false
	%RemoveStop.text = "Remove this stop"
	clear_status()
	title_text = stop.get_display_name()
	(%Stops as StationStopsList).show_stops(stop)
	(%Facilities as StationFacilityList).show_station(stop.interchange)
	(%Coverage as StationCoverageList).show_coverage(stop)
	(%Inventory as StationStockView).show_inventory(stop)
	_show_lines()
	_coverage.show(stop)


## The Lines tab: the Line Manager's table with only the lines that stop at this station, so the player sees
## why people wait here: no line, no vehicles on it, or one that comes too rarely.
func _show_lines() -> void:
	var list: LineList = %Lines
	list.filter = func(line: TransitLine) -> bool: return line.calls_at_station(stop)
	(list.get_node("%NoLines") as Label).text = "No line stops here yet. Make one in the Line Manager (L)."
	list.refresh()


## A building's "Remove" was pressed once. Only one removal is asked about at a time.
func _on_facility_removal_asked(facility: StationFacility3D) -> void:
	_confirming = false
	%RemoveStop.text = "Remove this stop"
	show_status("Remove the building \"%s\"? No refund." % facility.type.display_name, StatusTone.ACCENT)


func _on_facility_removed() -> void:
	clear_status()
	# The Inventory tab shows the room, too.
	(%Inventory as StationStockView).show_inventory(stop)
	# It may reach fewer homes and industries.
	(%Coverage as StationCoverageList).show_coverage(stop)
	_coverage.show(stop)
	# The pressed button is gone.
	%CancelButton.grab_focus()


## First press: say what will go and ask again. Second press: erase and close.
func _on_remove_pressed() -> void:
	(%Facilities as StationFacilityList).cancel_removal()
	var error: String = StopEraser.removal_error(stop)
	if not error.is_empty():
		_confirming = false
		%RemoveStop.text = "Remove this stop"
		show_status(error, StatusTone.ERROR)
		return
	if not _confirming:
		_confirming = true
		%RemoveStop.text = "Confirm removal"
		var what: String = "%s with its last stop" % stop.get_display_name() if StopEraser.takes_station(stop) \
			else "this stop of %s" % stop.get_display_name()
		var lost: String = StopEraser.loss_summary(stop)
		show_status("Remove %s?%s No refund." % [what, " Lost with it: %s." % lost if not lost.is_empty() else ""], StatusTone.ACCENT)
		return
	error = StopEraser.erase(stop)
	if not error.is_empty():
		_confirming = false
		%RemoveStop.text = "Remove this stop"
		show_status(error, StatusTone.ERROR)
		return
	close_all()
