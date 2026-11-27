class_name ClickRef extends Resource

@export var entity_type: StringName
@export var entity_num: int

func _init(_type: StringName, _num: int):
	self.entity_type = _type
	self.entity_num = _num

func get_type_str() -> String:
	return String(self.entity_type)
