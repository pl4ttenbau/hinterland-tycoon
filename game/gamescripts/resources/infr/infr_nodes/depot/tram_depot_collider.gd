## Click target of a tram depot: opens the tram buy dialog (BaseEntityClickHandler).
class_name TramDepotCollider extends ClickableCollider

var depot_obj: TramDepotData:
	get():
		var depot3d: TramDepot3D = self.get_parent_node_3d()
		return depot3d.depot

func get_click_ref() -> ClickRef:
	return ClickRef.new(EnumEntityType.TRAM_DEPOT, self.depot_obj.num)
