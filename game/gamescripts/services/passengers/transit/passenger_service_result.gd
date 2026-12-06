## What happened when a vehicle served passengers at a stop (PassengerTransitManager.serve_stop()).
class_name PassengerServiceResult extends RefCounted

## Passengers who got off and reached their target: they leave the simulation and earn the fare.
var completed: int = 0
## Passengers who got off to change to another route: they now wait at the stop's interchange.
var changing: int = 0
## Passengers who got on.
var boarded: int = 0
## Why the stop could not be served, or "" when it was. Partial service (a full vehicle, a full
## waiting room) is no error: whoever does not fit simply stays where they are.
var error: String = ""

func _to_string() -> String:
	return "completed %d, changing %d, boarded %d%s" % [self.completed, self.changing, self.boarded,
		", error: " + self.error if not self.error.is_empty() else ""]
