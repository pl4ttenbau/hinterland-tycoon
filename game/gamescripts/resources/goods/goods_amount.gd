class_name GoodsAmount extends RefCounted

@export_storage var res_key: String

@export_storage var amount: float

func _init(_res_key: String, _amount: float) -> void:
	self.res_key = _res_key
	self.amount = _amount
