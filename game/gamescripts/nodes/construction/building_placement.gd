## One attempt to place a building chosen in the build picker: shows the preview, asks the site rules, and hands the
## chosen placement to the subclass, which builds. Lives until then, or until the player cancels.
##
## Subclasses: MinePlacement, FacilityPlacement.
@abstract
class_name BuildingPlacement extends Node

var _world: WorldMapScene
var _definition: BuildableType
## The building to be placed, outside the scene tree until it is built. Whoever builds it sets this to null.
var _building: Node3D
var _preview: BuildPreview


## Returns false, and goes away, if nothing can be built now.
func begin(world: WorldMapScene, selection: BuildChoice) -> bool:
	if not is_instance_valid(world) or not is_instance_valid(world.terrain) \
			or not is_instance_valid(Managers.construction) or not _services_ready():
		queue_free()
		return false
	_world = world
	_definition = selection.definition
	world.add_child(self)
	_start_preview(selection)
	return true


#region For subclasses
## Whether everything this kind of building needs is there.
@abstract func _services_ready() -> bool

## Whether the chosen scene is the right kind of building.
@abstract func _is_suitable(building: Node) -> bool

## The player chose this placement (position and turn) and the preview is gone. Build, or ask further questions, and call
## queue_free() at the end.
@abstract func _on_placement_chosen(placement: Transform3D) -> void

## Override for rules that only this kind of building has (see SiteRules).
func _extra_rules() -> Array[Callable]:
	return []

## Override to show something about the place while the building is moved.
func _on_site_changed(_position: Vector3) -> void:
	pass
#endregion


func _start_preview(selection: BuildChoice) -> void:
	if not _can_open_dialog():
		queue_free()
		return
	var building: Node = selection.building.instantiate()
	var model: Node = selection.preview.instantiate()
	if not _is_suitable(building) or not model is Node3D:
		building.free()
		model.free()
		queue_free()
		return

	_building = building
	_preview = BuildPreview.new()
	_preview.terrain = _world.terrain
	_preview.construction = Managers.construction
	_preview.model = model
	_preview.model.transform = selection.model_transform
	_preview.validate_site = _site_error
	_preview.site_changed.connect(_on_site_changed)
	_preview.closed.connect(_preview_closed, CONNECT_ONE_SHOT)
	add_child(_preview)


func _preview_closed(result: Variant) -> void:
	# The next step starts once the preview has left the tree, as only one dialog may be open.
	if result is Transform3D:
		_preview.tree_exited.connect(_on_placement_chosen.bind(result), CONNECT_ONE_SHOT | CONNECT_DEFERRED)
	else:
		queue_free()


## Where the building's root goes: the chosen placement, on top of the turn and scale the scene has itself.
func _building_transform(placement: Transform3D) -> Transform3D:
	return Transform3D(placement.basis * _building.basis, placement.origin)


## Why the building can't stand there, or "".
func _site_error(placement: Transform3D) -> String:
	if not is_instance_valid(Managers.construction) or not _services_ready() or not is_instance_valid(_building):
		return "Construction is unavailable here."
	return Managers.construction.site_error(_world, _building, _building_transform(placement), _extra_rules())


func _can_open_dialog() -> bool:
	return _world == GlobalState.world_container and is_instance_valid(_world.terrain) \
		and is_instance_valid(Managers.construction) and _services_ready() \
		and UiState.current_diag == null and not UiState.in_main_menu


func _exit_tree() -> void:
	if is_instance_valid(_building):
		_building.free()
