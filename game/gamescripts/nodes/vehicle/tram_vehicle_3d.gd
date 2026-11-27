## Root of a tram vehicle scene (assets/meshes/vehicles/tram/<key>/model_<key>.tscn).
##
## A tram is a rail vehicle on tram track: it is placed and moved like a RailVehicle3D in a Train3D,
## so forks, signal blocks and coupled trailers work the same way. Only the infrastructure differs
## (EnumInfrDomain.TRAM instead of RAIL), and that is handled by the movement path, not here.
## For now this class only names the scene type; tram-specific behaviour (e.g. the U-turn at a
## line end) belongs here once the movement exists.
##
## Scene conventions, the same as for rail vehicles (see doc/vehicle-import-workflow.md):
## - Godot forward is -Z, wheel treads at local Y = 0, centred between the two ends, so the
##   catalog length_metres (end to end) gives the spacing to a coupled trailer.
## - The mesh is an external model scene instance (mesh/mesh_<key>.tscn), not edited in place.
## - A VehicleCollider child (StaticBody3D, hidden) makes the tram clickable.
@icon("res://assets/icons/nodes_3d/icon_locomotive.svg")
class_name TramVehicle3D extends RailVehicle3D
