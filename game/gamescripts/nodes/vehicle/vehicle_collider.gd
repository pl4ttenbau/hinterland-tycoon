## The body of a rail vehicle, a direct child of its RailVehicle3D. Clicking it boards the train
## (RailVehicle3D.on_click()). A class of its own because StationArea notices trains by it.
class_name VehicleCollider extends ClickableCollider

@export var vehicle3d: RailVehicle3D:
	get(): 
		var par_node: Node3D = self.get_parent_node_3d()
		if !par_node is RailVehicle3D:
			Loggie.error("parent of \"%s\" is not RailVehicle3D" % self.get_path())
			return null
		else:
			return self.get_parent_node_3d() as RailVehicle3D
