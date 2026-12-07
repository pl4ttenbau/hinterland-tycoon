@tool
@icon("res://assets/icons/icon_industry_white.png")
class_name IndustryType extends Resource

@export var key: String
@export var name: String
@export var building: IndustryBuildingType
@export var workers: int
@export var requires: Array[TransformedGood] = []
@export var produces: Array[TransformedGood] = []


func _init(_key: String = "", _name: String = "", _building: IndustryBuildingType = null,
		_workers: int = 0, _requires: Array[TransformedGood] = [], _produces: Array[TransformedGood] = []) -> void:
	key = _key
	name = _name
	building = _building
	workers = _workers
	# Copies, so a recipe never shares its row list with the caller (or a default argument).
	requires = _requires.duplicate()
	produces = _produces.duplicate()
