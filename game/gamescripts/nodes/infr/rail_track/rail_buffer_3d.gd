class_name RailBuffer3D extends GameEntity3D


@export var parent_node: RailNodeData:
	get(): return parent_node
	set(value):
		parent_node = value
		self.position = value.position
		self.adjust_rotation()

func adjust_rotation():
	if ! self.parent_node:
		Loggie.error("Cannot spawn track buffer correctly: not connected to rail node!")
		return
	var rot_target_node: RailNodeData = null
	if self.is_at_end():
		rot_target_node = self.parent_node.get_previous()
	else: 
		rot_target_node = self.parent_node.get_next()
	# A node at the world origin is a valid target; only a missing or coincident node has no direction.
	if rot_target_node != null and not rot_target_node.position.is_equal_approx(self.position):
		self.look_at_from_position(self.position, rot_target_node.position)

func is_at_end() -> bool: return self.parent_node.is_last()
