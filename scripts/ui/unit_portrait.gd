extends SubViewportContainer
## Static portraits use isolated worlds and strip gameplay after model setup.
var _blueprint: Dictionary
var _built := false
var model_bounds := AABB()

func setup(blueprint: Dictionary) -> void:
	_blueprint = blueprint
	if is_inside_tree():
		_build()

func _ready() -> void:
	_build()

func _build() -> void:
	if _built or _blueprint.is_empty():
		return
	_built = true
	var blueprint := _blueprint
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
	unit.prepare_portrait()
	_strip_gameplay(unit)
	model_bounds = preload("res://scripts/geometry_utils.gd").node_aabb(unit)
	var center := model_bounds.get_center()
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.position = center + Vector3(5, 3.5, -6).normalized() * 20
	camera.look_at(center)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var projected := AABB()
	for i in 8:
		var point := camera.global_transform.affine_inverse() * model_bounds.get_endpoint(i)
		projected = AABB(point, Vector3.ZERO) if i == 0 else projected.expand(point)
	camera.size = maxf(projected.size.x, projected.size.y) * 1.35
	camera.near = 0.05
	camera.far = 100
	camera.current = true
	var light := DirectionalLight3D.new()
	viewport.add_child(light)
	light.rotation_degrees = Vector3(-40, -35, 0)
	light.light_energy = 1.5
	var fill := DirectionalLight3D.new()
	viewport.add_child(fill)
	fill.rotation_degrees = Vector3(-20, 140, 0)
	fill.light_color = Color(0.65, 0.8, 1)
	fill.light_energy = 0.7
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.7, 0.75, 0.85)
	environment.environment.ambient_light_energy = 0.6
	viewport.add_child(environment)

func _strip_gameplay(node: Node) -> void:
	for child in node.get_children():
		if child.get_meta(&"selection_ignore", false) or child is Light3D or child is CPUParticles3D or child is GPUParticles3D:
			node.remove_child(child)
			child.free()
		else:
			_strip_gameplay(child)
	for group in node.get_groups():
		node.remove_from_group(group)
	if node is CollisionObject3D:
		node.collision_layer = 0
		node.collision_mask = 0
	node.set_process(false)
	node.set_physics_process(false)
	node.set_script(null)
