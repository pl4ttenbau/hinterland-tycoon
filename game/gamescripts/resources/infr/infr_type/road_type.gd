class_name RoadType extends Resource

var key: String
## Total usable width across the road, excluding shoulders and embankments.
var drivable_width_metres: float
## Running surface elevation at the centre relative to the road spline.
var mesh_height_metres: float
## The roadway's surface for generated roads, across the drivable width.
var texture: RoadTexture
## The flat shoulder top beside the roadway: shoulder_rural (grassy gravel) or shoulder_city (concrete).
var shoulder: RoadTexture
## The slope from the shoulder down into the terrain: grass for every type, so it blends in.
var slope: RoadTexture
## What the roadway fades into at its edges (RoadMeshBuilder.roadway_material(), the edge blend
## shader): roadside dirt. The shoulder texture where a type names none.
var edge: RoadTexture
