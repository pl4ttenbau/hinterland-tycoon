## Shared loading of one vehicle catalog (rail, road or tram) into the shared GameTypes vehicle catalog.
## Subclasses only name their domain and map one JSON entry; reading, validation and the
## all-or-nothing registration are the same for every domain.
@abstract
class_name AbstractVehicleTypesLoader extends AbstractGameTypeLoader

## Override for alternate catalogs or isolated tests. Subclasses set their default in _init().
var catalog_path: String

## Domain word for error messages, e.g. "rail".
@abstract func _domain_label() -> String

## One catalog entry to a definition, or null after pushing an error.
@abstract func _map_entry(entry: Dictionary) -> VehicleTypeData

func load_types() -> Error:
	var file: FileAccess = FileAccess.open(self.catalog_path, FileAccess.READ)
	if file == null:
		push_error("Cannot open %s vehicle catalog: %s" % [_domain_label(), self.catalog_path])
		return FileAccess.get_open_error()
	var parser := JSON.new()
	var error: Error = parser.parse(file.get_as_text())
	if error != OK:
		push_error("Invalid %s vehicle JSON at line %d: %s" % [_domain_label(), parser.get_error_line(), parser.get_error_message()])
		return error
	if not parser.data is Array:
		push_error("%s vehicle catalog must contain an array" % _domain_label().capitalize())
		return ERR_INVALID_DATA
	var definitions: Array[VehicleTypeData] = []
	for entry: Variant in parser.data:
		if not entry is Dictionary:
			return ERR_INVALID_DATA
		var definition: VehicleTypeData = _map_entry(entry)
		if definition == null:
			return ERR_INVALID_DATA
		definitions.append(definition)
	error = validate_keys(definitions)
	if error != OK:
		return error
	# Reject the whole batch before changing the catalog the other domains share,
	# so one bad catalog can neither half-register nor overwrite another domain's key.
	for definition: VehicleTypeData in definitions:
		if GameTypes.vehicle_types_dict.has(definition.key):
			push_error("Vehicle key is already registered: %s" % definition.key)
			return ERR_ALREADY_EXISTS
	for definition: VehicleTypeData in definitions:
		GameTypes.vehicle_types.append(definition)
		GameTypes.vehicle_types_dict[definition.key] = definition
	self.loading_finished.emit()
	return OK
