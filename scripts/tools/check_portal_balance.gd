extends SceneTree
class Economy extends Node:
	var balance := 1000.0
	func can_afford(cost): return balance >= cost
	func spend(cost):
		if not can_afford(cost): return false
		balance -= cost
		return true
class Director extends Node:
	func get_phase(): return &"combat"
func _initialize(): call_deferred("check")
func check():
	var economy := Economy.new()
	root.add_child(economy)
	economy.add_to_group("economy")
	var director := Director.new()
	root.add_child(director)
	director.add_to_group("wave_director")
	var gate = load("res://scenes/portal_gate.tscn").instantiate()
	root.add_child(gate)
	gate.set_process(false)
	gate.select_unit("construct")
	gate.select_auto_unit("sunlance_sentinel")
	gate._summon_timer = 0
	gate._tick_summon(0)
	assert(gate.selected_unit == "construct")
	assert(gate._allies.size() == 2)
	assert(gate._allies[0].get_meta("display_name") == "Sunlance Sentinel")
	assert(economy.balance == 720)
	assert(gate.summon_time_remaining() == 42)
	assert(gate.status_text().begins_with("RECHARGING"))
	gate._summon_timer = 0
	gate.select_unit("votive_twins")
	assert(gate.summon_plan().cost == 120)
	assert(gate.summon_reinforcements() == 2)
	assert(economy.balance == 600)
	assert(gate.summon_time_remaining() == 28)
	gate._summon_timer = 0
	economy.balance = 0
	assert(gate.summon_reinforcements() == 0)
	assert(gate.summon_time_remaining() == 0)
	assert(gate.status_text().begins_with("INSUFFICIENT MATERIALS"))
	economy.balance = 1000
	gate.max_active_allies = gate.active_allies() + 1
	assert(gate.status_text() == "PAIR NEEDS 2 FREE SLOTS")
	gate.select_unit("construct")
	assert(gate.summon_plan().count == 1 and gate.summon_plan().cost == 25)
	assert(gate.summon_ready())
	gate.max_active_allies = gate.active_allies()
	assert(gate.status_text() == "SQUAD AT CAPACITY")
	assert(not gate.summon_ready())
	print("PASS: independent auto choice, exact costs/cooldowns, pair pricing and insufficient funds")
	for ally in gate._allies: ally.queue_free()
	gate.queue_free()
	economy.queue_free()
	director.queue_free()
	quit()
