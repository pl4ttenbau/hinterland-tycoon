class_name GameEntityData extends Resource

@export var num: int

@export_storage var type: StringName

func _init(_type: StringName):
	self.type = _type
