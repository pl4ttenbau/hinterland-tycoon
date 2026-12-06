class_name ResBldCollider extends ClickableCollider

func get_click_ref() -> ClickRef:
	return ClickRef.new(EnumEntityType.RESIDENCIAL, -1)
