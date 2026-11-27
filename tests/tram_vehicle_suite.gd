extends RefCounted
## Tram vehicles (T4a): the tram catalog, TramVehicleTypeData kept apart from rail and road types,
## and the Königsberg tram scene (TramVehicle3D root, one atlas material, clickable collider).

const KEY: String = "koenigsberg_tram"

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func run(_tree: SceneTree) -> int:
	if GameTypes.ensure_initialized() != OK:
		push_error("Game catalogs failed to load")
		return 1
	for test: Callable in [test_catalog, test_mapper, test_scene]:
		check(test.call() == true, "%s completed without runtime errors" % test.get_method())
	print("Tram vehicle tests: %d failures" % failures)
	return 1 if failures > 0 else 0

func test_catalog() -> bool:
	var tram: VehicleTypeData = GameTypes.get_veh_type(KEY)
	check(tram is TramVehicleTypeData, "The Königsberg tram is loaded from the tram catalog")
	if not tram is TramVehicleTypeData:
		return true
	# Rail depots and the road spawn dialog filter on these classes, so a tram never shows up there.
	check(not tram is RailVehicleTypeData and not tram is RoadVehicleTypeData, "A tram is neither a rail nor a road vehicle type")
	check(tram.usable_infr.domain == EnumInfrDomain.TRAM and tram.usable_infr.subtype.is_empty(), "A tram runs on tram track, which has no gauge choice")
	check(tram.has_motor and tram.motor_type == GameEnums.MotorType.ELECTRIC and tram.capacity.goods_cat == BaseGoodsType.ResourceCategory.PASSENGER,
		"The tram is an electric passenger railcar")
	check(tram.get_purchase_price() == TramVehicleTypeData.PRICING.price_for(tram), "The stored price matches the rail pricing formula")
	return true

func test_mapper() -> bool:
	var entry: Dictionary = {"key": "t", "display_name": "T", "model_scene_path": "res://t.tscn", "max_speed_kmh": 25,
		"has_motor": true, "motor_type": "ELECTRIC", "length_metres": 9.0}
	var bare: TramVehicleTypeData = VehicleMapper.tram_type_dict_to_class(entry)
	check(bare != null and bare.usable_infr.domain == EnumInfrDomain.TRAM, "The tram catalog implies the TRAM domain")
	print("Checking invalid tram vehicle entries; the following errors are expected.")
	for usable: Dictionary in [{"domain": "RAIL"}, {"subtype": "1000_MM"}]:
		var bad: Dictionary = entry.duplicate(true)
		bad["usable_infr"] = usable
		check(VehicleMapper.tram_type_dict_to_class(bad) == null, "Rejected tram infrastructure: %s" % str(usable))
	return true

func test_scene() -> bool:
	var vehicle: RailVehicle3D = RailVehicle3D.of_vehicle_obj(VehicleData.of(KEY))
	check(vehicle is TramVehicle3D, "The tram scene root is a TramVehicle3D")
	var meshes: Array[Node] = vehicle.find_children("*", "MeshInstance3D", true, false)
	check(meshes.size() == 1, "The tram is one merged mesh")
	if meshes.size() == 1:
		var mesh := meshes[0] as MeshInstance3D
		check(mesh.name == "koenigsberg_tram" and mesh.layers == RenderLayers.VEHICLES, "The mesh is named after the tram and renders on Vehicles")
		check(mesh.mesh.get_surface_count() == 1, "The tram has one atlas material")
		var triangles: int = (mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		check(triangles == 3166, "The tram keeps its 3,166 triangles (got %d)" % triangles)
		var mat := mesh.get_active_material(0) as StandardMaterial3D
		check(mat != null and mat.albedo_texture != null and mat.normal_enabled and mat.normal_texture != null
			and mat.roughness_texture != null and mat.metallic_texture != null, "The atlas carries albedo, normal and metallic/roughness maps")
		var box: AABB = mesh.get_aabb()
		check(absf(box.size.z - vehicle.vehicle_obj.veh_type.length_metres) < 0.01 and absf(box.get_center().z) < 0.01,
			"The catalog length matches the mesh, centred between its ends")
		check(absf(box.position.y + 0.025) < 0.005, "Wheel treads sit at Y = 0, only the lifeguard reaches below")
	var collider := vehicle.get_node_or_null("VehicleCollider") as VehicleCollider
	check(collider != null and collider.vehicle3d == vehicle, "The tram is clickable through its VehicleCollider")
	vehicle.free()
	return true
