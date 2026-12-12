extends SceneTree
## Regression: one sealed approach cannot strand a wave or stale its warnings.
class Navigation extends Node:
	var blocked_angle := 0.0
	var blocked := false
	func is_initialized(): return true
	func height_at(_point): return 2.0
	func is_walkable_at(point):
		return not blocked or absf(wrapf(atan2(point.z, point.x) - blocked_angle, -PI, PI)) > 0.6
class Comms extends Node:
	func provides_intel(): return true
class Economy extends Node:
	var paid := 0.0
	var payments := 0
	func add_materials(amount):
		paid += amount
		payments += 1
func _initialize(): call_deferred("check")
func check():
	var director = load("res://scripts/components/battlefield_director.gd").new()
	root.add_child(director)
	director.set_process(false)
	var navigation := Navigation.new()
	root.add_child(navigation)
	director._navigation = navigation
	var comms := Comms.new()
	root.add_child(comms)
	comms.add_to_group("communications_arrays")
	var economy := Economy.new()
	root.add_child(economy)
	economy.add_to_group("economy")
	director._economy = economy
	var plan = director.get_spawn_plan(1)
	var original: Vector3 = plan[0].position
	director._update_spawn_warnings(0.1)
	navigation.blocked_angle = atan2(original.z, original.x)
	navigation.blocked = true
	director._update_spawn_warnings(0.1)
	var revised: Vector3 = plan[0].position
	assert(revised.distance_to(original) > 1.0)
	assert(navigation.is_walkable_at(revised))
	assert(director._warnings[0].global_position.is_equal_approx(revised + Vector3.UP * 0.25))
	var directions = director.get_attack_directions(1)
	assert(directions != "AWAITING VALID SPAWNS")
	director.skip_preparation()
	director._process(0.0)
	assert(director.get_phase() == &"combat")
	assert(director.get_active_enemies().size() == director.wave_enemy_count(1))
	var arrived := false
	for enemy in director.get_active_enemies():
		enemy.set_physics_process(false)
		enemy.get_node("Navigator").set_physics_process(false)
		assert(navigation.is_walkable_at(enemy.global_position))
		arrived = arrived or enemy.global_position.is_equal_approx(revised)
	assert(arrived)
	for enemy in director.get_active_enemies(): enemy.die()
	director._process(0.0)
	director._process(0.0)
	assert(economy.payments == 1)
	assert(economy.paid == director.reward_for_wave(1))
	print("PASS: blocked sector relocation, revised warnings, full wave and one reward")
	director.queue_free()
	navigation.queue_free()
	comms.queue_free()
	economy.queue_free()
	quit()
