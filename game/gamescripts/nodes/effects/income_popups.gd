## Shows the money the company earns where it is earned (economy plan 3d): listens to
## SignalBus.income_earned and puts an IncomePopup3D above the vehicle that delivered passengers or
## the stop where cargo was sold. What loading costs (SignalBus.goods_bought) shows the same way in its own colour.
##
## Payments at the same place within MERGE_SECONDS add up into the popup already showing there, so a
## bus unloading twelve passengers shows "+1,200 DM" once. Payments farther from the camera than
## MAX_DISTANCE show nothing: nobody would read them, and a big network would fill the sky.
##
## Short notes to the player at a place (SignalBus.place_note, PlaceNote3D) float up the same way; they
## never merge.
##
## Made by WorldServicesCoordinator, one per session. The popups are its children: a Node3D under the
## plain WorldServices node, so their positions are world positions.
class_name IncomePopups extends Node3D

## Seconds during which a further payment at the same place joins the open popup.
const MERGE_SECONDS: float = 0.75
## Farthest distance from the camera at which a payment is shown, in metres.
const MAX_DISTANCE: float = 150.0
## Height above the place for sites without known dimensions (industries, rail vehicles), in metres.
const DEFAULT_HEIGHT: float = 4.5
## Room between a road vehicle's roof and the text, in metres.
const ROOF_CLEARANCE: float = 0.8

## Site instance id → the popup last opened there; for costs the negative id, so they never mix with income.
var _open: Dictionary = {}


func _ready() -> void:
	SignalBus.income_earned.connect(show_income)
	SignalBus.goods_bought.connect(show_cost)
	SignalBus.place_note.connect(show_note)


## Show `amount` above `site`, joining a popup still young there. Returns the popup, or null when
## nothing is shown (no money, no site, or too far away to see).
func show_income(amount: float, site: Node3D) -> IncomePopup3D:
	return _show_money(amount, site, 1) if amount > 0.0 else null


## Show that `cost` was paid at `site`, like show_income().
func show_cost(cost: float, site: Node3D) -> IncomePopup3D:
	return _show_money(-cost, site, -1) if cost > 0.0 else null


func _show_money(amount: float, site: Node3D, direction: int) -> IncomePopup3D:
	if not is_instance_valid(site) or not site.is_inside_tree():
		return null
	if not _in_view(site.global_position):
		return null
	var key: int = direction * site.get_instance_id()
	var open: IncomePopup3D = _open.get(key) as IncomePopup3D
	if is_instance_valid(open) and not open.is_queued_for_deletion() and open.age < MERGE_SECONDS:
		open.add(amount)
		return open
	var popup: IncomePopup3D = IncomePopup3D.create(amount)
	popup.position = site.global_position + Vector3.UP * height_above(site)
	add_child(popup)
	_open[key] = popup
	popup.tree_exiting.connect(_forget.bind(key, popup), CONNECT_ONE_SHOT)
	return popup


## Show `note` above `site` (in the refusal colour when `refused`). Returns the note, or null when
## nothing is shown (no text, no site, or too far away to see).
func show_note(note: String, site: Node3D, refused: bool = false) -> PlaceNote3D:
	if note.is_empty() or not is_instance_valid(site) or not site.is_inside_tree():
		return null
	if not _in_view(site.global_position):
		return null
	var popup: PlaceNote3D = PlaceNote3D.of_text(note, refused)
	popup.position = site.global_position + Vector3.UP * height_above(site)
	add_child(popup)
	return popup


## How high above `site` the text starts: just over a road vehicle's roof, else DEFAULT_HEIGHT.
static func height_above(site: Node3D) -> float:
	var size: Variant = site.get("dimensions_metres")
	if size is Vector3 and (size as Vector3).y > 0.0:
		return (size as Vector3).y + ROOF_CLEARANCE
	return DEFAULT_HEIGHT


## Whether a payment at `point` is close enough to the camera to show. Without a camera (tests,
## loading) everything is shown.
func _in_view(point: Vector3) -> bool:
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	return camera == null or camera.global_position.distance_to(point) <= MAX_DISTANCE


func _forget(key: int, popup: IncomePopup3D) -> void:
	if _open.get(key) == popup:
		_open.erase(key)
