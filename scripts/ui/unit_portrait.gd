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
	unit.portrait_mode = true
	unit.process_mode = Node.PROCESS_MODE_DISABLED
	_prepare_generator(unit, true)
	viewport.add_child(unit)
	unit.prepare_portrait()
	var model := Node3D.new()
	model.name = "PortraitModel"
	viewport.add_child(model)
	_copy_meshes(unit, model)
	viewport.remove_child(unit)
	unit.free()
	unit = model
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

## Strip child gameplay scripts and groups BEFORE any _enter_tree/_ready runs.
func _prepare_generator(node: Node, root := false) -> void:
	for group in node.get_groups():
		node.remove_from_group(group)
	for child in node.get_children():
		if child is CollisionObject3D or child is AnimationPlayer or child is AnimationTree:
			node.remove_child(child)
			child.free()
		else:
			_prepare_generator(child)
	if not root:
		node.set_script(null)

func _copy_meshes(source: Node3D, destination: Node3D) -> void:
	for node in source.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null or not mesh.is_visible_in_tree() or mesh.get_meta(&"selection_ignore", false):
			continue
		var copy := MeshInstance3D.new()
		copy.mesh = mesh.mesh
		copy.material_override = mesh.material_override
		for surface in mesh.mesh.get_surface_count():
			copy.set_surface_override_material(surface, mesh.get_surface_override_material(surface))
		copy.transform = mesh.global_transform
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		destination.add_child(copy)
