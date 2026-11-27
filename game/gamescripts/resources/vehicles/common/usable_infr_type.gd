## type of infrastructure that a vehicle can use
## per example: ROAD but only level 2 (RURAL_ROAD)
## or rail tracks (RAIL) but only on 750mm (750_MM)
class_name UsableInfrType extends Resource

## One of EnumInfrDomain; JSON writes it as "domain": "RAIL".
@export var domain: StringName = EnumInfrDomain.RAIL
@export var subtype: String

#region Static Constructors
static func of_domain(_domain: StringName) -> UsableInfrType:
	var inst := UsableInfrType.new()
	inst.domain = _domain
	return inst
	
static func of(_domain: StringName, _subtype: String) -> UsableInfrType:
	var inst := UsableInfrType.of_domain(_domain)
	inst.subtype = _subtype
	return inst

static func of_dict(_dict: Dictionary) -> UsableInfrType:
	var inst := UsableInfrType.new()
	inst.domain = EnumInfrDomain.from_key(_dict.get("domain"))
	if _dict.has("subtype"):
		inst.subtype = _dict.get("subtype")
	return inst
#endregion
