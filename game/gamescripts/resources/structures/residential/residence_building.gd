## Created for every pre-placed res bld in TownBuildingsHolder class
class_name ResidenceBuildingData extends AbstractStructure

@export_storage var road_connection: RoadConnection

@export_storage var res_bld_type: ResBldType:
	get(): return self.bld_type as ResBldType

func _init(_town_num: int, _bld_type: ResBldType):
	super(EnumEntityType.RESIDENCIAL)
	self.town_num = _town_num
	self.bld_type = _bld_type
	# generate new bld num
	self.num = Residence3D.last_bld_num
	Residence3D.last_bld_num += 1
	# register in globals
	GlobalState.res_blds.append(self)


## How many people live here: both population groups of the type together (peasants and bourgeois).
func population() -> int:
	var count: int = 0
	if res_bld_type != null:
		for group: int in res_bld_type.pops:
			count += maxi(0, group)
	return count
