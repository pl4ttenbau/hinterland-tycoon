## The solid body of a house, a direct child of its Residence3D. Clicking it opens the ResidenceDialog
## (Residence3D.on_click()).
class_name ResBldCollider extends ClickableCollider


## The house this body belongs to; null when it stands alone or its data is not loaded.
func get_residence() -> ResidenceBuildingData:
	var house := get_parent() as Residence3D
	return house.res_bld_obj if house != null else null


func get_click_ref() -> ClickRef:
	return ClickRef.new(EnumEntityType.RESIDENCIAL, -1)
