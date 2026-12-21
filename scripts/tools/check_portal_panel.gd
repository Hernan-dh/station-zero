extends SceneTree
func _initialize(): call_deferred("check")
func check():
	var gate = load("res://scenes/portal_gate.tscn").instantiate()
	root.add_child(gate)
	gate.set_process(false)
	var before := get_nodes_in_group("combat_units").size()
	var registrations: Array[Node] = []
	node_added.connect(func(node: Node):
		for group in ["combat_units", "enemies", "allies", "enemy_navigators", "gloam_skaters"]:
			if node.is_in_group(group): registrations.append(node))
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
	for node in panel.find_children("*", "TextureRect", true, false):
		if node.get_script() != preload("res://scripts/ui/unit_portrait.gd"):
			continue
		node._build()
		assert(node._built)
		assert(node.model_bounds.size.length() > 0.1)
		portraits += 1
	assert(portraits == gate.SUMMON_UNITS.size())
	assert(registrations.is_empty())
	for viewport in panel.find_children("*", "SubViewport", true, false):
		var model = viewport.get_node("PortraitModel")
		assert(model.get_script() == null)
		for part in model.get_children():
			assert(part is MeshInstance3D and part.get_script() == null)
			assert(not part.is_processing() and not part.is_physics_processing())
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
