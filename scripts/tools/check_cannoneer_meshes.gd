extends SceneTree
func _initialize(): call_deferred("check")
func check():
	var scene = load("res://scenes/spore_cannoneer.tscn")
	var units: Array = []
	var meshes := {}
	var parts := 0
	for i in 8:
		var unit = scene.instantiate()
		root.add_child(unit)
		unit.set_physics_process(false)
		unit.set_process(false)
		unit.get_node("Navigator").set_physics_process(false)
		units.append(unit)
		for part in unit.get_node("Model").find_children("*", "MeshInstance3D", true, false):
			meshes[part.mesh.get_instance_id()] = true
			parts += 1
	print("MESH PROFILE: %d Cannoneers, %d model parts, %d unique model meshes" % [units.size(), parts, meshes.size()])
	assert(meshes.size() == 1)
	var target = load("res://scripts/components/combat_unit.gd").new()
	target.faction = &"ally"
	target.position = Vector3(0, 0, -5)
	root.add_child(target)
	target.set_physics_process(false)
	assert(units[0].try_attack(target))
	units[0]._process(0.1)
	assert(units[0].get_node("Model").rotation.x > 0)
	assert(units[1].get_node("Model").rotation.x == 0)
	assert(units[1].try_attack(target))
	units[1]._process(0.01)
	assert(units[1].get_node("Model").rotation.x > units[0].get_node("Model").rotation.x)
	units[0]._process(0.5)
	assert(units[0].get_node("Model").rotation.x == 0)
	assert(units[1].get_node("Model").rotation.x > 0)
	print("PASS: staggered attacks have independent recoil")
	for unit in units: unit.queue_free()
	target.queue_free()
	quit()
