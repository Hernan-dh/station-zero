extends SceneTree
func _initialize(): call_deferred("check")
func check():
	var gate = load("res://scenes/portal_gate.tscn").instantiate()
	root.add_child(gate)
	gate.set_process(false)
	var before := get_nodes_in_group("combat_units").size()
	var panel = load("res://scripts/ui/portal_gate_controls.gd").new()
	panel.bind(gate)
	root.add_child(panel)
	await process_frame
	await process_frame
	assert(panel._unit_buttons.size() == gate.SUMMON_UNITS.size())
	assert(get_nodes_in_group("combat_units").size() == before)
	for entry in gate.SUMMON_UNITS:
		assert(entry.health > 0 and entry.damage > 0 and not entry.ability.is_empty())
	var portraits := 0
	for node in panel.find_children("*", "SubViewportContainer", true, false):
		assert(node._built)
		assert(node.model_bounds.size.length() > 0.1)
		portraits += 1
	assert(portraits == gate.SUMMON_UNITS.size())
	gate.select_unit("lacquer_asp")
	assert(panel._unit_buttons.lacquer_asp.button_pressed)
	assert(panel.summon_terms.text.contains("120 MATERIALS"))
	assert(panel.summon_terms.text.contains("24.0s"))
	gate.select_auto_unit("sunlance_sentinel")
	assert(panel.auto_summary.text.contains("Sunlance Sentinel"))
	gate.select_unit("construct")
	assert(panel.summon_terms.text.contains("50 MATERIALS"))
	assert(panel.auto_summary.text.contains("Sunlance Sentinel"))
	print("PASS: discovered roster, model portraits without combat registration, stats and card selection")
	panel.queue_free()
	gate.queue_free()
	quit()
