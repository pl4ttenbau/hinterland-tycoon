class_name IndustryProductionTimer extends Timer

func _init(seconds: float = IndustryType.DEFAULT_BATCH_SECONDS) -> void:
	self.wait_time = seconds
	self.one_shot = false

func _ready() -> void:
	self.start()
