extends SceneTree
func _initialize(): call_deferred("check")
func check():
	var gate = load("res://scenes/portal_gate.tscn").instantiate()
	root.add_child(gate)
	gate.set_process(false)
	gate.auto_summon = false
	gate.max_active_allies = 30
	var enemy = load("res://scripts/components/combat_unit.gd").new()
	root.add_child(enemy)
	enemy.position = Vector3(3, 0, 3)
	enemy.set_physics_process(false)
	for blueprint in gate.SUMMON_UNITS:
		gate.select_unit(blueprint.id)
		gate._summon_timer = 0
		assert(gate.summon_reinforcements() == 2)
		var a = gate._allies[-2]
		var b = gate._allies[-1]
		assert(a.faction == &"ally" and a.is_in_group("allies"))
		assert(not a.is_in_group("enemies"))
		assert(a.Targeting.is_hostile(a, enemy))
		assert(not a.Targeting.is_hostile(a, gate))
		if blueprint.id == "votive_twins": assert(a._partner.get_ref() == b)
		a.set_physics_process(false)
		b.set_physics_process(false)
	gate.select_unit("votive_twins")
	gate.max_active_allies = gate.active_allies() + 1
	gate._summon_timer = 0
	assert(gate.summon_reinforcements() == 0)
	gate.set_grid_power(false)
	assert(not gate.summon_ready())
	print("PASS: all 11 summon choices, allied groups/hostility, paired Twins, cap and power")
	for ally in gate._allies: ally.queue_free()
	gate.queue_free()
	enemy.queue_free()
	quit()
