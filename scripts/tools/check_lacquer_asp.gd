extends SceneTree
func _initialize(): call_deferred("check")
func check():
	var asp = load("res://scenes/lacquer_asp.tscn").instantiate()
	root.add_child(asp)
	asp.set_process(false)
	asp.set_physics_process(false)
	asp.get_node("Navigator").set_physics_process(false)
	asp._update_body()
	for i in range(1, 31):
		asp.position = Vector3(i * 0.1, 0, 0)
		asp._update_body()
	for i in range(1, 16):
		asp.position = Vector3(3, 0, i * 0.1)
		asp._update_body()
	assert(asp._segments[2].global_position.z > 0.5)
	assert(absf(asp._segments[18].global_position.z) < 0.2)
	assert(asp._segments[18].global_position.x < 2)
	var tail: Vector3 = asp._segments[18].global_position
	asp.rotation.y = PI
	asp._update_body()
	assert(asp._segments[18].global_position.distance_to(tail) < 0.001)
	assert(asp.take_damage(20) == 10)
	assert(asp.take_damage(20) == 20)
	asp._process(8.1)
	assert(asp.take_damage(20) == 10)
	print("PASS: snake follows L-shaped travel, tail resists rigid yaw, coat recharges")
	asp.queue_free()
	quit()
