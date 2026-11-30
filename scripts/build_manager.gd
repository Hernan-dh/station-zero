extends Node3D
## Runtime construction. The player selects a blueprint, then clicks open
## terrain to place it. Placement spends construction materials, gives the new
## structure a collision body for navigation and selection, and notifies the
## shared navigation grid.

signal structure_built(structure: Node3D)
signal blueprint_changed(blueprint_id: String)
signal notice(message: String, is_error: bool)

const Layout = preload("res://scripts/world_layout.gd")
const Metadata = preload("res://scripts/metadata.gd")

const BLUEPRINTS := [
	{
		"id": "wall",
		"name": "Outpost Wall",
		"node_name": "OutpostWall",
		"scene": preload("res://scenes/models/outpost_wall.tscn"),
		"cost": 35,
		"energy_use": 0.0,
		"energy_generation": 0.0,
		"defense": true,
		"detail": "Destructible barrier. Blocks ground routes until enemies break through.",
	},
	{
		"id": "arc",
		"name": "Arc Launcher",
		"node_name": "ArcLauncher",
		"scene": preload("res://scenes/arc_launcher.tscn"),
		"cost": 160,
		"energy_use": 4.0,
		"energy_generation": 0.0,
		"defense": true,
		"detail": "Automatic arc turret. Draws 4 power; Navigation Beacon extends its range.",
	},
	{
		"id": "shield",
		"name": "Shield Generator",
		"node_name": "ShieldGenerator",
		"scene": preload("res://scenes/shield_generator.tscn"),
		"cost": 220,
		"energy_use": 6.0,
		"energy_generation": 0.0,
		"defense": true,
		"detail": "Absorbs damage aimed at nearby allied structures. Draws 6 power.",
	},
	{
		"id": "solar",
		"name": "Solar Array",
		"node_name": "SolarArray",
		"scene": preload("res://scenes/models/solar_array.tscn"),
		"cost": 140,
		"energy_use": 0.0,
		"energy_generation": 18.0,
		"defense": false,
		"detail": "Generates 18 power for the outpost grid.",
	},
]

@export var camera: Camera3D
@export var selection_ui: Node
@export var economy: Node
@export var structures_root: Node3D

var _by_id: Dictionary = {}
var _bounds: Dictionary = {}
var _counts: Dictionary = {}
var _active_id := ""
var _last_hit := Vector3.ZERO
var _last_valid := false
var _ghost: Node3D
var _ghost_body: MeshInstance3D
var _ghost_base: MeshInstance3D
var _ghost_material: StandardMaterial3D
var _ghost_box := BoxMesh.new()
var _ghost_cylinder := CylinderMesh.new()

func _ready() -> void:
	add_to_group("construction_manager")
	if structures_root == null:
		structures_root = get_parent() as Node3D
	if camera == null and get_parent() != null:
		camera = get_parent().get_node_or_null("CameraControls") as Camera3D
	if economy == null and get_parent() != null:
		economy = get_parent().get_node_or_null("Economy")
	for blueprint in BLUEPRINTS:
		var id: String = blueprint.id
		_by_id[id] = blueprint
		_bounds[id] = _blueprint_bounds(blueprint.scene)
		_counts[id] = 0
	_build_ghost()

func get_blueprints() -> Array:
	return BLUEPRINTS

func get_blueprint(blueprint_id: String) -> Dictionary:
	return _by_id.get(blueprint_id, {})

func active_blueprint_id() -> String:
	return _active_id

func is_placing() -> bool:
	return not _active_id.is_empty()

func select_blueprint(blueprint_id: String) -> void:
	if not _by_id.has(blueprint_id):
		return
	if _active_id == blueprint_id:
		cancel_placement()
		return
	var blueprint: Dictionary = _by_id[blueprint_id]
	if economy != null and not bool(economy.call("can_afford", blueprint.cost)):
		notice.emit("INSUFFICIENT MATERIALS • NEED %d" % blueprint.cost, true)
		return
	_active_id = blueprint_id
	_apply_ghost_size(blueprint_id)
	_ghost.visible = true
	blueprint_changed.emit(_active_id)

func cancel_placement() -> void:
	if _active_id.is_empty():
		return
	_active_id = ""
	_ghost.visible = false
	blueprint_changed.emit("")

## Called from the outpost click router. Returns true while placement mode
## consumes the click, even when the chosen spot is invalid.
func handle_selection(screen_position: Vector2) -> bool:
	if _active_id.is_empty():
		return false
	var hit := _raycast_terrain(screen_position)
	if hit.is_empty():
		notice.emit("AIM AT OPEN TERRAIN TO PLACE", true)
		return true
	_try_build(_active_id, hit.position)
	return true

func can_place_at(blueprint_id: String, world_position: Vector3) -> bool:
	if not _by_id.has(blueprint_id):
		return false
	if Vector2(world_position.x, world_position.z).length() > Layout.BATTLEFIELD_RADIUS - 2.0:
		return false
	var box: AABB = _bounds[blueprint_id]
	var radius := maxf(box.size.x, box.size.z) * 0.5 + 0.35
	var space := get_world_3d().direct_space_state
	if space == null:
		return false
	var shape := SphereShape3D.new()
	shape.radius = radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1 << 0
	query.collide_with_areas = false
	query.transform = Transform3D(Basis(), world_position + Vector3.UP * maxf(0.5, box.size.y * 0.5))
	return space.intersect_shape(query, 8).is_empty()

## Builds a structure at a world position. Returns the instance, or null when
## the spot is invalid or the outpost cannot pay.
func build_at(blueprint_id: String, world_position: Vector3, yaw := 0.0) -> Node3D:
	if not _by_id.has(blueprint_id):
		return null
	if not can_place_at(blueprint_id, world_position):
		notice.emit("CANNOT BUILD HERE", true)
		return null
	var blueprint: Dictionary = _by_id[blueprint_id]
	if economy != null and not bool(economy.call("spend", blueprint.cost)):
		notice.emit("INSUFFICIENT MATERIALS • NEED %d" % blueprint.cost, true)
		return null

	var structure := (blueprint.scene as PackedScene).instantiate() as Node3D
	_counts[blueprint_id] += 1
	var index: int = _counts[blueprint_id]
	structure.name = "%s%02d" % [blueprint.node_name, index]
	Metadata.set_display_name(structure, "%s %02d" % [blueprint.name, index])
	structure.add_to_group("structures")
	if blueprint.defense:
		structure.add_to_group("defenses")
	structure.set("energy_use", blueprint.energy_use)
	structure.set("energy_generation", blueprint.energy_generation)
	_add_placement_collider(structure, _bounds[blueprint_id])
	structure.position = structures_root.to_local(world_position)
	structure.rotation.y = yaw
	structures_root.add_child(structure)
	var navigation := get_tree().get_first_node_in_group("battlefield_navigation")
	if navigation != null and navigation.has_method("notify_environment_changed"):
		navigation.notify_environment_changed()
	structure_built.emit(structure)
	notice.emit("%s CONSTRUCTED • %d MATERIALS LEFT" % [blueprint.name.to_upper(), int(economy.call("get_materials")) if economy != null else 0], false)
	if economy != null and not bool(economy.call("can_afford", blueprint.cost)):
		cancel_placement()
	blueprint_changed.emit(_active_id)
	return structure

func _try_build(blueprint_id: String, world_position: Vector3) -> void:
	build_at(blueprint_id, world_position, _yaw_for(world_position))

func _process(_delta: float) -> void:
	if _active_id.is_empty() or camera == null:
		return
	var screen_position := get_viewport().get_mouse_position()
	var hit := _raycast_terrain(screen_position)
	_ghost.visible = not hit.is_empty()
	if hit.is_empty():
		_last_valid = false
		return
	_last_hit = hit.position
	_last_valid = can_place_at(_active_id, _last_hit)
	_ghost.global_position = _last_hit
	_ghost.rotation.y = _yaw_for(_last_hit)
	var color := Color(0.22, 0.95, 0.58, 0.34) if _last_valid else Color(1.0, 0.28, 0.18, 0.34)
	_ghost_material.albedo_color = color
	_ghost_material.emission = Color(color.r, color.g, color.b) * 0.55

func _unhandled_input(event: InputEvent) -> void:
	if _active_id.is_empty():
		return
	var cancel := event.is_action_pressed("ui_cancel")
	if event is InputEventMouseButton:
		cancel = cancel or (event.pressed and event.button_index == MOUSE_BUTTON_RIGHT)
	if cancel:
		cancel_placement()
		get_viewport().set_input_as_handled()

func _raycast_terrain(screen_position: Vector2) -> Dictionary:
	if camera == null:
		return {}
	var origin := camera.project_ray_origin(screen_position)
	var normal := camera.project_ray_normal(screen_position)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + normal * camera.far, 1 << 1)
	query.collide_with_areas = false
	return camera.get_world_3d().direct_space_state.intersect_ray(query)

func _yaw_for(world_position: Vector3) -> float:
	# Face the structure away from the outpost centre. Walls end up tangent to
	# the perimeter because their long axis is local X.
	return atan2(world_position.x, world_position.z)

func _add_placement_collider(structure: Node3D, box: AABB) -> void:
	var body := StaticBody3D.new()
	body.name = "PlacementCollider"
	body.collision_layer = 1 << 0
	body.collision_mask = 0
	var shape_node := CollisionShape3D.new()
	shape_node.name = "Shape"
	var shape := BoxShape3D.new()
	shape.size = box.size.max(Vector3.ONE * 0.25)
	shape_node.shape = shape
	shape_node.position = box.get_center()
	body.add_child(shape_node)
	structure.add_child(body)

func _blueprint_bounds(scene: PackedScene) -> AABB:
	var root := scene.instantiate() as Node3D
	var scan_root: Node3D = root
	var model := root.get_node_or_null("Model") as Node3D
	if model != null:
		scan_root = model
	var parts: Array[AABB] = []
	_collect_bounds(scan_root, Transform3D.IDENTITY, parts)
	var result := AABB()
	if parts.is_empty():
		result = AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)
	else:
		result = parts[0]
		for index in range(1, parts.size()):
			result = result.merge(parts[index])
	root.free()
	return result

func _collect_bounds(node: Node, xform: Transform3D, parts: Array[AABB]) -> void:
	if node is MeshInstance3D and node.mesh != null:
		parts.append(xform * node.mesh.get_aabb())
	for child in node.get_children():
		if child is Node3D:
			_collect_bounds(child, xform * child.transform, parts)

func _build_ghost() -> void:
	_ghost = Node3D.new()
	_ghost.name = "BuildPreview"
	_ghost.top_level = true
	add_child(_ghost)
	_ghost_material = StandardMaterial3D.new()
	_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_material.no_depth_test = true
	_ghost_material.albedo_color = Color(0.22, 0.95, 0.58, 0.34)
	_ghost_body = MeshInstance3D.new()
	_ghost_body.name = "Body"
	_ghost_body.mesh = _ghost_box
	_ghost_body.material_override = _ghost_material
	_ghost_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.add_child(_ghost_body)
	_ghost_base = MeshInstance3D.new()
	_ghost_base.name = "Footprint"
	_ghost_base.mesh = _ghost_cylinder
	_ghost_base.material_override = _ghost_material
	_ghost_base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.add_child(_ghost_base)
	_ghost.visible = false

func _apply_ghost_size(blueprint_id: String) -> void:
	var box: AABB = _bounds[blueprint_id]
	_ghost_box.size = box.size.max(Vector3.ONE * 0.25)
	_ghost_body.position = box.get_center()
	var radius := maxf(box.size.x, box.size.z) * 0.5
	_ghost_cylinder.top_radius = radius
	_ghost_cylinder.bottom_radius = radius
	_ghost_cylinder.height = 0.06
	_ghost_base.position = Vector3(0, 0.04, 0)
