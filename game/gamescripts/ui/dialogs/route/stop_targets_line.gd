## One line under the StopGoodsTable: where the passengers of one direction go, "↑ Going to:
## Knieper, Hauptbahnhof +2", and a Choose… button. Pure view: its StopTransferColumn writes the
## text, shows or hides it, and answers choose_requested by opening the station picker.
class_name StopTargetsLine extends HBoxContainer

## The player pressed Choose….
signal choose_requested()


func _ready() -> void:
	%Choose.pressed.connect(choose_requested.emit)


## Show `text` as the summary.
func show_summary(text: String) -> void:
	%Summary.text = text


## The summary shown now.
func summary_text() -> String:
	return %Summary.text
