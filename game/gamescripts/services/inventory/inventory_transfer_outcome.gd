## What InventoryTransferService.transfer_maximum() did with one stock row.
class_name InventoryTransferOutcome extends RefCounted

## How much moved: 0 when the target had no room or the source nothing left, which is no error.
var moved: float = 0.0
## The moved passengers reached their destination interchange and left the simulation (they were
## paid for instead of joining the target's stock). Known before the move, so also set when 0 moved.
var completes_trip: bool = false
## Why nothing could move at all (no access, the target never takes this good, ...), or "".
var error: String = ""
