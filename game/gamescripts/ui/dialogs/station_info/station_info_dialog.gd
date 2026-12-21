## Name, town and the Stops / Coverage / Inventory tabs of a clicked stop.
## Each tab is its own scene and fills itself from the stop.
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

## The dialog for `shown`, ready to add to the tree. Opened by clicking a stop in the world
## (BaseEntityClickHandler) or a station on the town screen (TownDialog).
static func create(shown: AbstractStation) -> StationInfoDialog:
	var dialog := (load(SCENE_PATH) as PackedScene).instantiate() as StationInfoDialog
	dialog.stop = shown
	return dialog


func _ready() -> void:
	# 1. Wiring.
	%CloseButton.pressed.connect(close_all)
	%RemoveStop.pressed.connect(_on_remove_pressed)
	if stop == null:
		close_all()
		return
	# 2. Identity: the full name, town included ("Wernigerode-HBF", see StationNames), so the town
	#    heading above it would only repeat the town.
	title_text = stop.get_display_name()
	%TownName.visible = false
	%StationNameInset.add_theme_constant_override("margin_left", 0)
	# 3. Content: each tab fills itself from the stop.
	(%Stops as StationStopsList).show_stops(stop)
	(%Coverage as StationCoverageList).show_coverage(stop)
	(%Inventory as StationStockView).show_inventory(stop)
	# 4. Focus.
	%CloseButton.grab_focus()


## First press: say what will go and ask again. Second press: erase and close.
func _on_remove_pressed() -> void:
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
