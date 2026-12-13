extends SceneTree
func _initialize(): call_deferred("check")
func check():
	var defender = load("res://scripts/components/combat_unit.gd").new()
	defender.faction = &"ally"
	root.add_child(defender)
	defender.set_physics_process(false)
	var history = defender.get_node("MovementHistory")
	history.set_physics_process(false)
	history._physics_process(0.0)
	for i in range(1, 31):
		defender.position = Vector3(mini(i, 15) * 0.1, 0, maxi(i - 15, 0) * 0.1)
		history._physics_process(0.1)
	var spool = load("res://scenes/backspool.tscn").instantiate()
	root.add_child(spool)
	spool.set_physics_process(false)
	spool.get_node("Navigator").set_physics_process(false)
	assert(spool.use_ability(&"recall_track", defender))
	var visual: Node
	for child in root.get_children():
		if child.get_script() == preload("res://scripts/components/recall_track_effect.gd"):
			visual = child
	assert(visual != null)
	assert(visual._echoes.size() == 4)
	assert(visual._point_at(1.5).distance_to(Vector3(1.5, 0, 0)) < 0.01)
	visual._process(0.2)
	assert(visual._echoes[0].position.z < 1.5)
	visual._process(2.0)
	assert(visual.is_queued_for_deletion())
	assert(not spool.use_ability(&"recall_track", defender))
	history._physics_process(0.375)
	assert(defender.position.distance_to(Vector3(1.5, 0, 0)) < 0.01)
	history._physics_process(0.375)
	assert(defender.position.length() < 0.01)
	assert(not defender.has_status_effect(&"backspool_rewind"))
	assert(not history.can_rewind())
	print("PASS: three-second L-shaped path replay, cooldown and movement release")
	spool.queue_free()
	defender.queue_free()
	quit()
