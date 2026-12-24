## Scenes for Deco Splines must be in a subfolder of the "meshes/deco/paths"-folder and
## named <spline_key>_spline.tscn
@icon("res://assets/icons/nodes_3d/icon_deco.svg")
class_name DecoSpline3D extends GameEntity3D

@export var spline: DecoSplineData:
	get(): return self.entity
	set(value): 
		self.entity = value
		self._build_curve()
	
@export var curve: Curve3D:
	set(value): 
		curve = value
		$PathMesh3D/Path3D.curve = value
	get(): return $PathMesh3D/Path3D.curve

func _build_curve():
	var temp_curve: Curve3D = Curve3D.new()
	for point: Vector3 in self.spline.points:
		temp_curve.add_point(point)
	self.curve = temp_curve

## Stand the spline on the ground instead of on the heights in its data. `height_at` returns the ground
## height at a world position (WorldMapScene.get_height_at); that fits because spline points are world
## coordinates and the node stays at the origin.
func follow_ground(height_at: Callable) -> void:
	self.curve = GroundCurve.follow(self.curve, height_at)
