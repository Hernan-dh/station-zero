extends SceneTree
class Navigation extends Node:
	func is_initialized(): return true
	func is_walkable_at(p): return p.x >= 0
	func height_at(_p): return 0.0
	func path_to_point(_from, to, _flying): return PackedVector3Array([to])
func _initialize(): call_deferred("check")
func check():
	var navigation := Navigation.new()
	root.add_child(navigation)
	navigation.add_to_group("battlefield_navigation")
	var gate = load("res://scenes/portal_gate.tscn").instantiate()
	root.add_child(gate)
	gate.set_process(false)
	assert(not gate.set_rally_point(Vector3(-1, 0, 0)))
	assert(gate.set_rally_point(Vector3(20, 0, 0)))
	gate.select_unit("lacquer_asp")
	gate._summon_timer = 0
	assert(gate.summon_reinforcements() == 2)
	var ally = gate._allies[0]
	assert(ally.rally_point == Vector3(20, 0, 0))
	var navigator = ally.get_node("Navigator")
	navigator._navigation = navigation
	navigator.set_physics_process(false)
	ally.set_physics_process(false)
	navigator._request_route()
	assert(navigator.is_moving())
	assert(navigator._path[-1] == ally.rally_point)
	var hostile = load("res://scripts/components/combat_unit.gd").new()
	root.add_child(hostile)
	hostile.set_physics_process(false)
	hostile.position = Vector3(50, 0, 0)
	assert(ally._select_combat_target() == null)
	hostile.position = Vector3(21, 0, 0)
	assert(ally._select_combat_target() == hostile)
	assert(gate.set_rally_point(Vector3(5, 0, 0)))
	assert(ally.rally_point == Vector3(5, 0, 0))
	hostile.queue_free()
	for unit in gate._allies: unit.queue_free()
	gate.queue_free()
	navigation.queue_free()
	print("PASS: rally validation, summon inheritance, route, defense boundary and retasking")
	quit()
