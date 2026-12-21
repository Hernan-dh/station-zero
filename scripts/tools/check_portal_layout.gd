extends SceneTree
func _initialize(): call_deferred("check")
func check():
	var gate = load("res://scenes/portal_gate.tscn").instantiate()
	root.add_child(gate)
	gate.set_process(false)
	var selection = load("res://scripts/selection_ui.gd").new()
	root.add_child(selection)
	var controls = load("res://scripts/ui/portal_gate_controls.gd").new()
	controls.bind(gate)
	selection.add_object_controls(gate, controls, -430)
	selection.set_selection(gate)
	for resolution in [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(800, 600), Vector2i(640, 600)]:
		root.size = resolution
		await process_frame
		selection._fit_selected_panel()
		await process_frame
		await process_frame
		var area: Rect2 = selection.selection_panel.get_global_rect()
		assert(area.position.y >= 0)
		assert(area.position.x >= 0 and area.end.x <= root.get_visible_rect().size.x)
		if not controls.columns.vertical:
			assert(controls.roster_pane.get_global_rect().end.x <= controls.actions_pane.global_position.x)
		assert(area.end.y <= root.get_visible_rect().size.y)
		var button_rect: Rect2 = controls.summon_button.get_global_rect()
		var auto_rect: Rect2 = controls.auto_button.get_global_rect()
		assert(area.encloses(button_rect) and area.encloses(auto_rect))
		var before: Vector2 = controls.summon_button.global_position
		controls.roster_scroll.scroll_vertical = 800
		await process_frame
		assert(controls.summon_button.global_position.is_equal_approx(before))
	print("PASS: responsive side-by-side/stacked panel fits 1920x1080 through 640x600 and summon controls stay fixed while scrolling")
	selection.queue_free()
	gate.queue_free()
	quit()
