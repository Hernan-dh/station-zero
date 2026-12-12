extends SceneTree
class Navigation extends Node:
	var probes := 0
	var blocked_point := Vector3.INF
	func is_initialized(): return true
	func height_at(_point): return 2.0
	func is_walkable_at(point):
		probes += 1
		return Vector2(point.x - blocked_point.x, point.z - blocked_point.z).length() > 1.0
class Comms extends Node:
	var online := false
	func provides_intel(): return online
func _initialize(): call_deferred("check")
func check():
	var d = load("res://scripts/components/battlefield_director.gd").new()
	root.add_child(d)
	d.set_process(false)
	d._wave = 29
	var nav := Navigation.new()
	root.add_child(nav)
	d._navigation = nav
	var comms := Comms.new()
	root.add_child(comms)
	comms.add_to_group("communications_arrays")
	var plan = d.get_spawn_plan(30)
	nav.probes = 0
	var start := Time.get_ticks_usec()
	for i in 6000: d._update_spawn_warnings(1.0 / 60.0)
	print("OFFLINE PROFILE: 6000 frames, %d walkability probes, %d microseconds" % [nav.probes, Time.get_ticks_usec() - start])
	assert(nav.probes == 0)
	comms.online = true
	d._update_spawn_warnings(0.1)
	var old: Vector3 = plan[0].position
	nav.blocked_point = old
	d._update_spawn_warnings(0.1)
	var revised: Vector3 = plan[0].position
	assert(not revised.is_equal_approx(old))
	assert(d._warnings[0].global_position.is_equal_approx(revised + Vector3.UP * 0.25))
	d._start_wave()
	var found := false
	for enemy in d.get_active_enemies():
		found = found or enemy.global_position.is_equal_approx(revised)
	assert(found)
	print("PASS: restored communications updates warning to actual late-wave entry")
	d.queue_free()
	nav.queue_free()
	comms.queue_free()
	quit()
