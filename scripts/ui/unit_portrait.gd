extends SubViewportContainer
## Static portraits use isolated worlds and strip gameplay after model setup.
func setup(blueprint: Dictionary) -> void:
	custom_minimum_size = Vector2(88, 80)
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var viewport := SubViewport.new()
	viewport.size = Vector2i(176, 160)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)
	var scene: PackedScene = blueprint.scene
	var unit: Node3D = scene.instantiate() if scene != null else preload("res://scripts/components/reinforcement.gd").new()
	viewport.add_child(unit)
	if unit.has_method("_update_body"):
		unit._update_body()
	_strip_gameplay(unit)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.position = Vector3(5, 3.5, -6)
	camera.look_at(Vector3(0, 1, 0))
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 5.8
	camera.current = true
	var light := DirectionalLight3D.new()
	viewport.add_child(light)
	light.rotation_degrees = Vector3(-40, -35, 0)
	light.light_energy = 2.0

func _strip_gameplay(node: Node) -> void:
	for child in node.get_children():
		_strip_gameplay(child)
	for group in node.get_groups():
		node.remove_from_group(group)
	if node is CollisionObject3D:
		node.collision_layer = 0
		node.collision_mask = 0
	node.set_process(false)
	node.set_physics_process(false)
	node.set_script(null)
