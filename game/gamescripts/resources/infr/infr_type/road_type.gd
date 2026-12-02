class_name RoadType extends Resource

var key: String
var scene: PackedScene
## Total usable width across the road, excluding shoulders and embankments.
var drivable_width_metres: float
## Running surface elevation at the centre relative to the road spline.
var mesh_height_metres: float
## The roadway's surface for generated roads, across the drivable width.
var texture: RoadTexture
## The band beside the roadway, down into the terrain: shoulder_rural or shoulder_city.
var shoulder: RoadTexture
