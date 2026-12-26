## Who can own things (OwnerData.kind), as named constants instead of a numbered enum (see EnumEntityType).
class_name EnumOwnerKind extends RefCounted

## The player's company.
const PLAYER := &"PLAYER"
const INDUSTRY := &"INDUSTRY"
## A town or city. None owns anything yet.
const CITY := &"CITY"

const ALL: Array[StringName] = [PLAYER, INDUSTRY, CITY]

static func is_valid(value: Variant) -> bool:
	return (value is String or value is StringName) and StringName(value) in ALL
