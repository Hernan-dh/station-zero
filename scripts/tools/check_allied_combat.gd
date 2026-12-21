extends SceneTree
const Unit = preload("res://scripts/components/combat_unit.gd")
const Structure = preload("res://scripts/components/damageable_structure.gd")
func _initialize(): call_deferred("check")
func check():
	var gate = load("res://scenes/portal_gate.tscn").instantiate()
	root.add_child(gate)
	gate.set_process(false)
	gate.max_active_allies = 30
	var hostile = Unit.new()
	hostile.max_health = 10000
	hostile.health = 10000
	hostile.position = Vector3(30, 0, 30)
	root.add_child(hostile)
	hostile.set_physics_process(false)
	var history = hostile.get_node("MovementHistory")
	history.set_physics_process(false)
	history._physics_process(0.0)
	for i in 30:
		hostile.position.x += 0.02
		history._physics_process(0.1)
	var friendly = Structure.new()
	root.add_child(friendly)
	for blueprint in gate.SUMMON_UNITS:
		gate.select_unit(blueprint.id)
		gate._summon_timer = 0
		assert(gate.summon_reinforcements() == 2)
		var ally = gate._allies[-1]
		ally.set_rally_point(hostile.global_position)
		ally.global_position = hostile.global_position + Vector3(0, 0, 1)
		ally.set_physics_process(false)
		var before: float = hostile.health
		assert(ally.try_attack(hostile))
		ally._on_attack_impact()
		assert(hostile.health < before)
		assert(not ally.try_attack(friendly))
		for ability in ally.abilities:
			assert(not ability._can_affect(ally, friendly))
			if blueprint.id == "backspool":
				assert(ally.use_ability(&"recall_track", hostile))
				assert(hostile.has_status_effect(&"backspool_rewind"))
	print("PASS: full summoned roster attacks hostiles, rejects friendly hits; allied Recall Track works")
	for ally in gate._allies: ally.queue_free()
	gate.queue_free()
	hostile.queue_free()
	friendly.queue_free()
	quit()

