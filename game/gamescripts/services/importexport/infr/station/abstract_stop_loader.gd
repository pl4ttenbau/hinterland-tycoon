@abstract
@icon("res://assets/icons/icon_station_white.png")
## What rail and road stop loading have in common: turning the interchange catalog's stop records of
## one domain into registered stops, after checking every anchor against the loaded lines.
##
## Subclasses (StationsHolder for rail, RoadStopsLoader for road) only say which domain and line store
## they serve and own their views (platforms, bus shelters). The anchor check lives here once, as
## anchor_fits(), and InterchangesLoader uses the same check for its whole-catalog validation.
class_name AbstractStopLoader extends Node

## Stops of this loader's domain by num.
var by_num: Dictionary = {}
var is_loaded: bool = false

#region Subclass contract
## The domain of the stops this loader handles (EnumInfrDomain.RAIL or ROAD).
@abstract func domain() -> StringName
## The store holding this domain's lines, or null while it is not loaded.
@abstract func _line_store() -> AbstractInfrLineStore
## The subclass's typed stop list (Array[RailStationData] / Array[RoadStationData]).
@abstract func _stop_list() -> Array

## Called once after all stops of a load are registered.
func _on_stops_loaded() -> void:
	pass
#endregion

#region Loading
func load_stops(catalog: InterchangesLoader = null) -> Error:
	if self.is_loaded:
		return OK
	if catalog == null:
		catalog = Managers.interchanges
	var lines: AbstractInfrLineStore = self._line_store()
	if catalog == null or not catalog.is_loaded or lines == null:
		return ERR_UNCONFIGURED
	# Validate all anchors before any stop is registered, so a bad record leaves no partial network.
	for definition: Dictionary in catalog.stop_definitions:
		if definition["domain"] == self.domain() and not AbstractStopLoader.anchor_fits(definition, lines):
			return ERR_INVALID_DATA
	for definition: Dictionary in catalog.stop_definitions:
		if definition["domain"] != self.domain():
			continue
		var stop: AbstractStation = StopMapper.stop_from_dict(definition)
		if stop == null:
			return ERR_INVALID_DATA
		var error: Error = catalog.register_stop(stop, int(definition["interchangeNum"]))
		if error != OK:
			return error
		self.register_stop(stop)
	self.is_loaded = true
	self._on_stops_loaded()
	return OK

## Whether a stop record's line exists in `lines` and has the anchor's node (offsets are clamped to the line).
## The one anchor check for stop records; the record must already be valid for StopMapper.
static func anchor_fits(definition: Dictionary, lines: AbstractInfrLineStore) -> bool:
	return anchor_problem(definition, lines).is_empty()

## Why a stop record's anchor doesn't fit `lines`, in words for the error log ("track 20 does not
## exist…"), or "" when it fits. Says which line and node, so a stop left behind by deleted or
## renumbered infrastructure can be found in the JSON at once (2026-12-06: a removed branch line left
## two stations behind, and "Stop 6 references missing infrastructure or node" didn't say which).
static func anchor_problem(definition: Dictionary, lines: AbstractInfrLineStore) -> String:
	var line_key: String = EnumInfrDomain.num_key(definition["domain"])
	var line_num: int = int(definition.get(line_key, -1))
	var line_word: String = "track" if definition["domain"] == EnumInfrDomain.RAIL else "road"
	var line: AbstractInfrLine = lines.find(line_num) if lines != null else null
	if line == null:
		return "%s %d does not exist (deleted or renumbered?)" % [line_word, line_num]
	var place: LineAnchor = LineAnchor.from_dict(definition)
	if place == null:
		return "its nodeIndex/nodeOffset is no valid number (%s / %s)" % [definition.get("nodeIndex"), definition.get("nodeOffset", 0)]
	if not place.is_valid_on(line):
		return "node %d is not on %s %d, which has nodes 0–%d (shortened?)" % [place.node_index, line_word, line_num, line.node_count() - 1]
	return ""

## Index the stop and resolve its world position from its line and anchor. The anchor is normalized
## here, once the line exists: records may name any node, the invariant wants the nearest one.
## Also used for stops built at runtime (StationCreator).
func register_stop(stop: AbstractStation) -> void:
	var line: AbstractInfrLine = self._line_store().find(stop.line_num)
	stop.anchor = stop.anchor.normalized(line)
	stop.position = stop.anchor.position_on(line)
	self._stop_list().append(stop)
	self.by_num[stop.num] = stop

## Forget an erased stop and free its view (StopEraser). The catalog is InterchangesLoader's business.
func remove_stop(stop: AbstractStation) -> void:
	self._stop_list().erase(stop)
	self.by_num.erase(stop.num)
	self._free_view(stop)

## Free the 3D view of an erased stop; each domain keeps its views its own way.
func _free_view(_stop: AbstractStation) -> void:
	pass
#endregion

#region Lookup
## The stop with this number, or null.
func find(num: int) -> AbstractStation:
	return self.by_num.get(num)

## The stops standing on one line, e.g. to keep the line from being erased or edited under them.
func stops_on_line(line_num: int) -> Array[AbstractStation]:
	var found: Array[AbstractStation] = []
	for stop: AbstractStation in self._stop_list():
		if stop.line_num == line_num:
			found.append(stop)
	return found
#endregion
