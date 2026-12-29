## Every passenger trip that failed in the last days: from which town to which, how many, and why. It answers
## "where is the next line worth it?".
##
## Two SignalBus signals feed it, wired by WorldServicesCoordinator:
## - passengers_gave_up: they waited at a station and went home (StationGoodsSpawner.send_home());
## - trip_failed: they never got to a station, or found it full (StationGoodsSpawner.spawn_rnd_passenger()).
##
## Only the last KEEP_DAYS game days count, today included, so problems the player has solved fade out by themselves.
##
## Published as Managers.unserved_trips, a fresh one per session. Data only, so no Node; not saved, like the lines.
class_name UnservedTrips extends RefCounted

## 3 game days are up to 36 real minutes at the default pace: long enough to collect telling numbers (one trip is
## planned every 1.5 seconds on the whole map), short enough to see that a new line helps
## (the number no longer growing already shows that, user 2026-12-25).
const KEEP_DAYS: int = 3

## "from to reason" → the trips.
var _trips: Dictionary[String, UnservedTrip] = {}


#region Counting
## `amount` passengers waiting at `interchange` for interchange `target_num` gave up.
func count_gave_up(interchange: InterchangeData, target_num: int, amount: int) -> void:
	if interchange == null or not is_instance_valid(Managers.interchanges):
		return
	var target: InterchangeData = Managers.interchanges.by_num.get(target_num)
	if target == null:
		return # Their station was removed while they waited.
	var transit: PassengerTransitManager = Managers.passenger_transit
	var has_line: bool = is_instance_valid(transit) and transit.is_reachable(interchange.num, target_num)
	record(interchange.connected_town, target.connected_town,
		UnservedTrip.Reason.WAITED if has_line else UnservedTrip.Reason.NO_LINE, amount)


## One person did not even get to wait at a station.
func count_failed(origin: ResidenceBuildingData, destination: ResidenceBuildingData, reason: int) -> void:
	if origin != null and destination != null:
		record(_town(origin.town_num), _town(destination.town_num), reason as UnservedTrip.Reason)


## Add `amount` passengers to today's count. Places without a town are left out: there is no name to show.
func record(from: TownData, to: TownData, reason: UnservedTrip.Reason, amount: int = 1) -> void:
	if from == null or to == null or reason == UnservedTrip.Reason.NONE or amount <= 0:
		return
	var key: String = "%d %d %d" % [from.num, to.num, reason]
	if not _trips.has(key):
		_trips[key] = UnservedTrip.new(from, to, reason)
	var by_day: Dictionary[int, int] = _trips[key].by_day
	var day: int = _today()
	by_day[day] = by_day.get(day, 0) + amount
#endregion


## The failed trips of the last days, most passengers first, equal ones by name; with `town` only those from or to it.
func get_all(town: TownData = null) -> Array[UnservedTrip]:
	_drop_old_days()
	var result: Array[UnservedTrip] = []
	for trip: UnservedTrip in _trips.values():
		if town == null or trip.touches(town):
			result.append(trip)
	result.sort_custom(_comes_first)
	return result


## Many trips have the same few passengers. Without a fixed order among them, rows would swap places on every redraw.
static func _comes_first(a: UnservedTrip, b: UnservedTrip) -> bool:
	if a.amount() != b.amount():
		return a.amount() > b.amount()
	if a.from != b.from:
		return a.from.town_name.naturalnocasecmp_to(b.from.town_name) < 0
	if a.to != b.to:
		return a.to.town_name.naturalnocasecmp_to(b.to.town_name) < 0
	return a.reason < b.reason


## Done when someone looks; until then a few old numbers do no harm.
func _drop_old_days() -> void:
	var oldest: int = _today() - KEEP_DAYS + 1
	for key: String in _trips.keys():
		var by_day: Dictionary[int, int] = _trips[key].by_day
		for day: int in by_day.keys():
			if day < oldest:
				by_day.erase(day)
		if by_day.is_empty():
			_trips.erase(key)


static func _today() -> int:
	return GameClock.day_of(Managers.clock.whole_minutes()) if is_instance_valid(Managers.clock) else 1


static func _town(num: int) -> TownData:
	for town: TownData in GlobalState.towns:
		if town != null and town.num == num:
			return town
	return null
