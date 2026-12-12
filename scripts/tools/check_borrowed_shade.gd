extends SceneTree
const Unit = preload("res://scripts/components/combat_unit.gd")
const Status = preload("res://scripts/components/status_effect.gd")
func _initialize(): call_deferred("check")
func check():
	var ground = Unit.new()
	root.add_child(ground)
	var hunter = Unit.new()
	hunter.faction = &"ally"
	hunter.position = Vector3(-7, 0, 0)
	hunter.engagement_range = 20
	root.add_child(hunter)
	var skaters: Array = []
	for i in 2:
		var skater = load("res://scenes/gloam_skater.tscn").instantiate()
		root.add_child(skater)
		skater.position = Vector3(i * 2, 3, 0)
		skater.set_physics_process(false)
		skater.get_node("Navigator").set_physics_process(false)
		skaters.append(skater)
	ground.set_physics_process(false)
	hunter.set_physics_process(false)
	assert(ground.has_status_effect(&"borrowed_shade"))
	ground.position = Vector3(-5, 0, 0)
	assert(not ground.has_status_effect(&"borrowed_shade"))
	assert(hunter._select_combat_target() == ground)
	ground.position = Vector3.ZERO
	var stun = Status.new()
	stun.id = &"stun"
	stun.stun = true
	skaters[0].add_status_effect(stun)
	assert(ground.has_status_effect(&"borrowed_shade"))
	skaters[1].add_status_effect(stun)
	assert(not ground.has_status_effect(&"borrowed_shade"))
	assert(hunter._select_combat_target() == ground)
	skaters[1].remove_status_effect(&"stun")
	assert(ground.has_status_effect(&"borrowed_shade"))
	skaters[1].position.x = 10
	assert(not ground.has_status_effect(&"borrowed_shade"))
	print("PASS: immediate exit/reacquisition, stun, and overlapping active shadows")
	for skater in skaters: skater.queue_free()
	ground.queue_free()
	hunter.queue_free()
	quit()

