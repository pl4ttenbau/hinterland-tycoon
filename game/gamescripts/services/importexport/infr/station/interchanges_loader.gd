@icon("res://assets/icons/icon_station_white.png")
class_name InterchangesLoader extends Node


signal interchanges_loaded(interchanges: Array[InterchangeData])
signal stops_linked()

var interchanges: Array[InterchangeData] = []
var by_num: Dictionary = {}
## One manual stop-ID namespace across both domains, independent of parent IDs.
var stops_by_num: Dictionary = {}
var stop_definitions: Array[Dictionary] = []
var is_loaded: bool = false
## The catalog file last loaded, named in error messages ("" for definitions given directly).
var catalog_path: String = ""
## Why the last load or validation failed, in words; "" when it didn't. Read by
## WorldServicesCoordinator to say why a map can't start. Static because the catalog checks are.
static var last_problem: String = ""

func load_interchanges(map_key: String, catalog_path: String = "") -> Error:
	var path: String = catalog_path if not catalog_path.is_empty() else MapPaths.json(map_key, "interchanges")
	self.catalog_path = path
	last_problem = ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		last_problem = "Cannot open interchange catalog: %s" % path
		push_error(last_problem)
		return FileAccess.get_open_error()
	var parser := JSON.new()
	var error: Error = parser.parse(file.get_as_text())
	if error != OK:
		last_problem = "Invalid interchange JSON in %s at line %d: %s" % [path, parser.get_error_line(), parser.get_error_message()]
		push_error(last_problem)
		return error
	return self.load_definitions(parser.data)

## Validate the entire catalog before publishing any parent. Stop Resources are
## deliberately not constructed here: every interchange must exist first.
func load_definitions(records: Variant) -> Error:
	var error: Error = validate_definitions(records)
	if error != OK:
		return error
	self.clear()
	for record: Dictionary in records:
		_create_interchange(record)
	self.is_loaded = true
	self.interchanges_loaded.emit(self.interchanges)
	return OK

static func validate_definitions(records: Variant) -> Error:
	if not records is Array:
		return _invalid("Interchange catalog must contain an array")
	var parent_ids: Dictionary = {}
	var stop_ids: Dictionary = {}
	var rail_anchors: Dictionary = {}
	for record: Variant in records:
		var error: Error = _validate_interchange_record(record, parent_ids)
		if error != OK:
			return error
		for stop: Variant in record["stops"]:
			error = _validate_stop_record(stop, stop_ids, rail_anchors, _describe_record(record))
			if error != OK:
				return error
	return OK

static func _validate_interchange_record(record: Variant, parent_ids: Dictionary) -> Error:
	# The record itself (fields, types) is the mapper's; numbering across records is the catalog's.
	var problem: String = InterchangeMapper.validation_error(record)
	if not problem.is_empty():
		return _invalid(problem)
	var parent_id: int = int(record["num"])
	if parent_ids.has(parent_id):
		return _invalid("Duplicate interchange number %d" % parent_id)
	parent_ids[parent_id] = true
	return OK

## The station of a raw record, for error messages: "Farm" (Rossin).
static func _describe_record(record: Dictionary) -> String:
	return "\"%s\" (%s)" % [record.get("name", "?"), record.get("townName", "no town")]

## `stop_ids` maps every stop number seen so far to the station (`owner`) that has it, so a number used
## twice can name both of them.
static func _validate_stop_record(stop: Variant, stop_ids: Dictionary, rail_anchors: Dictionary, owner: String) -> Error:
	var problem: String = StopMapper.validation_error(stop)
	if not problem.is_empty():
		return _invalid(problem)
	for shared_field: String in ["name", "townNum", "townName", "interchangeNum"]:
		if stop.has(shared_field):
			return _invalid("Stop %s belongs to its parent interchange" % shared_field)
	var stop_id: int = int(stop["num"])
	if stop_ids.has(stop_id):
		return _invalid("Duplicate stop number %d across rail/road stops: used by %s and by %s. Give one of them a free number" % [
			stop_id, stop_ids[stop_id], owner])
	stop_ids[stop_id] = owner
	return _validate_rail_place(stop, rail_anchors)

## Same track, node and offset (to the centimetre): two platforms in one place. Road stops are not
## checked: two of them may share a place, e.g. one per direction.
static func _validate_rail_place(stop: Dictionary, rail_anchors: Dictionary) -> Error:
	if stop["domain"] != EnumInfrDomain.RAIL:
		return OK
	var place: LineAnchor = LineAnchor.from_dict(stop)
	var key: String = "%d:%s" % [int(stop["trackNum"]), place]
	if rail_anchors.has(key):
		return _invalid("Two rail stops use track %d at %s" % [int(stop["trackNum"]), place])
	rail_anchors[key] = true
	return OK

func _create_interchange(record: Dictionary) -> void:
	# Validated with the whole catalog before, so the mapper cannot fail here.
	var interchange: InterchangeData = InterchangeMapper.interchange_from_dict(record)
	self.interchanges.append(interchange)
	self.by_num[interchange.num] = interchange
	for stop: Dictionary in record["stops"]:
		var definition: Dictionary = stop.duplicate(true)
		# Membership comes from nesting, never from a conflicting child field.
		definition["interchangeNum"] = interchange.num
		self.stop_definitions.append(definition)

## Infrastructure must be loaded before this pass. Fail before either stop loader
## can register a partial rail/road network. Uses the stop loaders' own anchor check.
func validate_anchors(rails: RailTrackStore, roads: RoadStore) -> Error:
	if not self.is_loaded:
		return ERR_UNCONFIGURED
	for definition: Dictionary in self.stop_definitions:
		var lines: AbstractInfrLineStore = rails if definition["domain"] == EnumInfrDomain.RAIL else roads
		var problem: String = AbstractStopLoader.anchor_problem(definition, lines)
		if not problem.is_empty():
			return _invalid("Stop %d of %s can't be placed: %s. Move or remove it in %s" % [int(definition["num"]),
				_describe_interchange(self.by_num.get(int(definition["interchangeNum"]))), problem,
				self.catalog_path if not self.catalog_path.is_empty() else "the interchange catalog"])
	return OK

## "interchange 6 \"Town\" (Chaplanovo)", for error messages.
static func _describe_interchange(interchange: InterchangeData) -> String:
	if interchange == null:
		return "an unknown interchange"
	var town: String = " (%s)" % interchange.town_name if not interchange.town_name.is_empty() else ""
	return "interchange %d \"%s\"%s" % [interchange.num, interchange.interchange_name, town]

func register_stop(stop: AbstractStation, interchange_num: int) -> Error:
	if not self.is_loaded or not self.by_num.has(interchange_num):
		return ERR_UNCONFIGURED
	if self.stops_by_num.has(stop.num):
		return ERR_ALREADY_EXISTS
	stop.interchange = self.by_num[interchange_num]
	stop.interchange.stops.append(stop)
	stop.interchange.update_room()
	self.stops_by_num[stop.num] = stop
	return OK

## Take an erased stop out of the catalog and out of its interchange and town. When it was the
## interchange's last stop, the interchange goes too: out of the catalog, its connections and town
## released explicitly (stops only hold it weakly, see AbstractStation.interchange). Returns whether
## the interchange went.
func unregister_stop(stop: AbstractStation) -> bool:
	self.stops_by_num.erase(stop.num)
	var town: TownData = stop.connected_town
	if town != null:
		town.stations.erase(stop)
	stop.connected_town = null
	stop.connections.clear_houses()
	stop.connections.clear_industries()
	var interchange: InterchangeData = stop.interchange
	stop.interchange = null
	if interchange == null:
		return false
	interchange.stops.erase(stop)
	if not interchange.stops.is_empty():
		interchange.update_room()
		return false
	_disconnect_interchange(interchange)
	self.interchanges.erase(interchange)
	self.by_num.erase(interchange.num)
	return true

func next_interchange_num() -> int:
	var result: int = 0
	for number: int in by_num:
		result = maxi(result, number + 1)
	return result

func next_stop_num() -> int:
	var result: int = 0
	for number: int in stops_by_num:
		result = maxi(result, number + 1)
	return result

func create_runtime_interchange(title: String, town: TownData) -> InterchangeData:
	if not is_loaded or title.strip_edges().is_empty() or town == null:
		return null
	var interchange := InterchangeData.new()
	interchange.num = next_interchange_num()
	interchange.interchange_name = title.strip_edges()
	interchange.town_num = town.num
	interchange.town_name = town.town_name
	interchange.connected_town = town
	interchanges.append(interchange)
	by_num[interchange.num] = interchange
	return interchange

## A building belongs once to the interchange with the closest reachable stop.
## Retain every reachable stop in that interchange for later boarding/routing.
## `cargo`: for an industry, not a home.
func find_access(position: Vector3, cargo: bool) -> Dictionary:
	var best: Dictionary = {}
	var best_distance: float = INF
	for interchange: InterchangeData in interchanges:
		var reachable: Array[AbstractStation] = interchange.reachable_stops(position, cargo)
		if reachable.is_empty():
			continue
		var distance: float = position.distance_squared_to(reachable[0].position)
		if best.is_empty() or distance < best_distance or (is_equal_approx(distance, best_distance) and interchange.num < best.interchange.num):
			best = {"interchange": interchange, "stops": reachable}
			best_distance = distance
	return best

func _on_map_towns_loaded(towns: Array[TownData]) -> void:
	var towns_by_num: Dictionary = {}
	for town: TownData in towns:
		towns_by_num[town.num] = town
	for interchange: InterchangeData in self.interchanges:
		var town: TownData = towns_by_num.get(interchange.town_num)
		interchange.connected_town = town
		if town == null:
			continue
		if interchange.town_name.is_empty():
			interchange.town_name = town.town_name
		for stop: AbstractStation in interchange.stops:
			stop.connected_town = town
			town.connect_new_station(stop)

func clear() -> void:
	# Break Resource back-references explicitly when a session is unloaded.
	for interchange: InterchangeData in self.interchanges:
		_disconnect_interchange(interchange)
	self.interchanges.clear()
	self.by_num.clear()
	self.stops_by_num.clear()
	self.stop_definitions.clear()
	self.is_loaded = false

func _disconnect_interchange(interchange: InterchangeData) -> void:
	interchange.connections.clear_houses()
	interchange.connections.clear_industries()
	for stop: AbstractStation in interchange.stops:
		var town: TownData = stop.connected_town
		if town != null:
			town.stations.erase(stop)
		stop.connected_town = null
	interchange.stops.clear()
	interchange.connected_town = null

static func _invalid(message: String) -> Error:
	last_problem = message
	push_error(message)
	return ERR_INVALID_DATA

func _exit_tree() -> void:
	self.clear()
