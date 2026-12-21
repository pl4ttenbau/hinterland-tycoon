## PlayerFlashlight: the torch the player carries while walking, switched with F (the `lights`
## action, see PlayerControl). In a vehicle the same key switches the vehicle's lights instead.
##
## It hangs below the walking camera in player.tscn, so it points wherever the player looks; the
## beam's look (range, angle, colour, energy) is tuned there in the inspector, not in code.
##
## Two separate flags decide whether it shines:
## - `on` is the player's switch: it stays as it was while driving, so a torch switched on before
##   boarding is still on after getting off.
## - `suspended` is set by PlayerAvatar while walking is suspended (driving): the walking body stays
##   behind where the player boarded, and a torch left shining there would light an empty spot.
class_name PlayerFlashlight extends SpotLight3D

## Emitted when the player switches the torch, not when driving hides it.
signal switched(on: bool)

var on: bool = false:
	set(value):
		if on == value:
			return
		on = value
		_update_visible()
		switched.emit(value)

var suspended: bool = false:
	set(value):
		suspended = value
		_update_visible()


func _ready() -> void:
	_update_visible()


## Flips the torch and returns the new state.
func toggle() -> bool:
	on = not on
	return on


func _update_visible() -> void:
	visible = on and not suspended
