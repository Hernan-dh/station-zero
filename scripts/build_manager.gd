extends Node3D
## Runtime construction. The player selects a blueprint, aims at open terrain,
## optionally rotates the structure, then clicks to build it. Placement spends
## construction materials, checks the structure's oriented footprint against
## terrain and existing obstacles, and gives the new structure a collision body
## for navigation and selection. Constructed structures can also be demolished
## for a partial material refund. The preview shows a translucent copy of the
## actual building model.

signal structure_built(structure: Node3D)
signal structure_demolished(structure: Node3D)
signal blueprint_changed(blueprint_id: String)
signal demolition_changed(active: bool)
signal placement_feedback(message: String, valid: bool)
signal notice(message: String, is_error: bool)

const Layout = preload("res://scripts/world_layout.gd")
const Metadata = preload("res://scripts/metadata.gd")

const ROTATION_STEP := PI / 12.0
const PLACEMENT_MARGIN := 0.35
const MAX_SLOPE := 0.5
const MAX_HEIGHT_DELTA := 1.1
const DEMOLITION_REFUND := 0.5
const TERRAIN_LAYER := 1 << 1
const OBSTACLE_LAYER := 1 << 0
const GROUND_RAY_TOP := 80.0
const GROUND_RAY_BOTTOM := -40.0
const MAX_RAY_PASSES := 12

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
	{
		"id": "beacon",
		"name": "Navigation Beacon",
		"node_name": "NavigationBeacon",
		"scene": preload("res://scenes/navigation_beacon.tscn"),
		"cost": 90,
		"energy_use": 2.0,
		"energy_generation": 0.0,
		"defense": false,
		"detail": "Detects nearby hostiles and extends Arc Launcher range. Draws 2 power.",
	},
	{
		"id": "comms",
		"name": "Communications Array",
		"node_name": "CommunicationsArray",
		"scene": preload("res://scenes/communications_array.tscn"),
		"cost": 130,
		"energy_use": 2.0,
		"energy_generation": 0.0,
		"defense": false,
		"detail": "Provides advance wave intel. Draws 2 power; Antennas extend coverage.",
	},
	{
		"id": "antenna",
		"name": "Communications Antenna",
		"node_name": "CommunicationsAntenna",
		"scene": preload("res://scenes/models/communications_antenna.tscn"),
		"cost": 60,
		"energy_use": 1.5,
		"energy_generation": 0.0,
		"defense": false,
		"detail": "Extends Communications Array coverage by one wave. Draws 1.5 power.",
	},
	{
		"id": "relay",
		"name": "Aether Relay",
		"node_name": "AetherRelay",
		"scene": preload("res://scenes/aether_relay.tscn"),
		"cost": 120,
		"energy_use": 3.0,
		"energy_generation": 0.0,
		"defense": false,
		"detail": "Accelerates nearby structure cooldowns. Draws 3 power.",
	},
	{
		"id": "sunfall",
		"name": "Sunfall Array",
		"node_name": "SunfallArray",
		"scene": preload("res://scenes/sunfall_array.tscn"),
		"cost": 320,
		"energy_use": 8.0,
		"energy_generation": 0.0,
		"defense": true,
		"detail": "Calls an orbital area strike on the densest hostile cluster. Draws 8 power.",
	},
	{
		"id": "portal",
		"name": "Portal Gate",
		"node_name": "PortalGate",
		"scene": preload("res://scenes/portal_gate.tscn"),
		"cost": 280,
		"energy_use": 5.0,
		"energy_generation": 0.0,
		"defense": false,
		"detail": "Summons allied aether constructs during combat. Draws 5 power.",
	},
	{
		"id": "crate",
		"name": "Service Crate",
		"node_name": "ServiceCrate",
		"scene": preload("res://scenes/models/service_crate.tscn"),
		"cost": 50,
		"energy_use": 0.0,
		"energy_generation": 0.0,
		"defense": false,
		"detail": "Raises construction-material storage capacity by 400 while it stands.",
	},
]

@export var camera: Camera3D
@export var selection_ui: Node
@export var economy: Node
@export var structures_root: Node3D

var _by_id: Dictionary = {}
var _bounds: Dictionary = {}
var _footprints: Dictionary = {}
var _counts: Dictionary = {}
var _built: Dictionary = {}
var _active_id := ""
var _demolishing := false
var _last_hit := Vector3.ZERO
var _last_valid := false
var _yaw := 0.0
var _manual_rotation := false
var _last_feedback := ""
var _last_feedback_valid := false
var _ghost: Node3D
var _ghost_model: Node3D
var _ghost_model_material: StandardMaterial3D
var _ghost_footprint: MeshInstance3D
var _ghost_footprint_material: StandardMaterial3D
var _ghost_footprint_mesh := BoxMesh.new()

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
		_footprints[id] = _blueprint_footprint(_bounds[id])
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

func is_demolishing() -> bool:
	return _demolishing

func placement_yaw() -> float:
	return _yaw

func select_blueprint(blueprint_id: String) -> void:
	if not _by_id.has(blueprint_id):
		return
	if _active_id == blueprint_id:
		cancel_placement()
		return
	if _demolishing:
		_set_demolishing(false)
	var blueprint: Dictionary = _by_id[blueprint_id]
	if economy != null and not bool(economy.call("can_afford", blueprint.cost)):
		notice.emit("INSUFFICIENT MATERIALS • NEED %d" % blueprint.cost, true)
		return
	_active_id = blueprint_id
	_manual_rotation = false
	_yaw = 0.0
	_apply_ghost_blueprint(blueprint_id)
	_ghost.rotation.y = _yaw
	_ghost.visible = true
	_last_feedback = ""
	_last_feedback_valid = false
	blueprint_changed.emit(_active_id)

func cancel_placement() -> void:
	if _active_id.is_empty():
		return
	_active_id = ""
	_ghost.visible = false
	_manual_rotation = false
	_last_feedback = ""
	_last_feedback_valid = false
	blueprint_changed.emit("")

func start_demolition() -> void:
	if _demolishing:
		return
	if not _active_id.is_empty():
		cancel_placement()
	_set_demolishing(true)
	notice.emit("DEMOLITION MODE • CLICK A CONSTRUCTED STRUCTURE", false)

func cancel_demolition() -> void:
	if not _demolishing:
		return
	_set_demolishing(false)

func toggle_demolition() -> void:
	if _demolishing:
		cancel_demolition()
	else:
		start_demolition()

func rotate_placement(steps: int) -> void:
	if _active_id.is_empty() or steps == 0:
		return
	_manual_rotation = true
	_yaw = wrapf(_yaw + float(steps) * ROTATION_STEP, -PI, PI)
	if is_instance_valid(_ghost):
		_ghost.rotation.y = _yaw
		_emit_feedback("READY • ROTATION %03d°" % roundi(fposmod(rad_to_deg(_yaw), 360.0)), true)

func rotate_left() -> void:
	rotate_placement(-1)

func rotate_right() -> void:
	rotate_placement(1)

## Called from the outpost click router. Returns true while placement or
## demolition mode consumes the click, even when the chosen spot is invalid.
func handle_selection(screen_position: Vector2) -> bool:
	if _demolishing:
		_handle_demolition_click(screen_position)
		return true
	if _active_id.is_empty():
		return false
	var hit := _raycast_terrain(screen_position)
	if hit.is_empty():
		notice.emit("AIM AT OPEN TERRAIN TO PLACE", true)
		return true
	_try_build(_active_id, hit.position)
	return true

## Validates an oriented footprint against terrain and surrounding obstacles.
## Returns a dictionary with valid, reason, ground and yaw.
func evaluate_placement(blueprint_id: String, world_position: Vector3, yaw := INF) -> Dictionary:
	if not _by_id.has(blueprint_id):
		return {"valid": false, "reason": "UNKNOWN BLUEPRINT", "ground": world_position.y, "yaw": 0.0}
	var placement_yaw := _placement_yaw(world_position) if is_inf(yaw) else yaw
	var footprint: Dictionary = _footprints[blueprint_id]
	var center: Vector2 = footprint.center
	var half: Vector2 = footprint.half
	var basis := Basis(Vector3.UP, placement_yaw)
	var locals := _footprint_samples(center, half)
	var heights: Array[float] = []
	for local in locals:
		var point := world_position + basis * Vector3(local.x, 0.0, local.y)
		if Vector2(point.x, point.z).length() > Layout.BATTLEFIELD_RADIUS - 1.0:
			return {"valid": false, "reason": "OUTSIDE BATTLEFIELD", "ground": world_position.y, "yaw": placement_yaw}
		var height := _terrain_height_at(point.x, point.z)
		if is_nan(height):
			return {"valid": false, "reason": "PLACEMENT OFF TERRAIN", "ground": world_position.y, "yaw": placement_yaw}
		heights.append(height)
	var min_height := heights[0]
	var max_height := heights[0]
	for height in heights:
		min_height = minf(min_height, height)
		max_height = maxf(max_height, height)
	var max_slope := 0.0
	for index in heights.size():
		for other in range(index + 1, heights.size()):
			var distance := locals[index].distance_to(locals[other])
			if distance <= 0.001:
				continue
			max_slope = maxf(max_slope, absf(heights[index] - heights[other]) / distance)
	if max_slope > MAX_SLOPE:
		return {"valid": false, "reason": "TERRAIN TOO STEEP • %d%% GRADE" % roundi(max_slope * 100.0), "ground": max_height, "yaw": placement_yaw}
	if max_height - min_height > MAX_HEIGHT_DELTA:
		return {"valid": false, "reason": "GROUND TOO UNEVEN", "ground": max_height, "yaw": placement_yaw}
	var ground := max_height + 0.02

	var space := get_world_3d().direct_space_state
	if space == null:
		return {"valid": false, "reason": "PHYSICS UNAVAILABLE", "ground": ground, "yaw": placement_yaw}
	var body_height := clampf(float(footprint.bounds.size.y), 0.8, 8.0)
	var shape := BoxShape3D.new()
	shape.size = Vector3(half.x * 2.0, body_height, half.y * 2.0)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = OBSTACLE_LAYER
	query.collide_with_areas = false
	query.exclude = _unit_rids()
	var offset := basis * Vector3(center.x, 0.0, center.y)
	var query_center := world_position + offset + Vector3.UP * (ground + body_height * 0.5 + 0.05)
	query.transform = Transform3D(basis, query_center)
	var hits := space.intersect_shape(query, 32)
	if not hits.is_empty():
		var blocker := _blocking_name(hits)
		var reason := "BLOCKED BY OBSTACLE" if blocker.is_empty() else "BLOCKED BY %s" % blocker.to_upper()
		return {"valid": false, "reason": reason, "ground": ground, "yaw": placement_yaw}
	return {"valid": true, "reason": "", "ground": ground, "yaw": placement_yaw}

func can_place_at(blueprint_id: String, world_position: Vector3, yaw := INF) -> bool:
	return bool(evaluate_placement(blueprint_id, world_position, yaw).valid)

## Builds a structure at a world position. Returns the instance, or null when
## the spot is invalid or the outpost cannot pay.
func build_at(blueprint_id: String, world_position: Vector3, yaw := INF) -> Node3D:
	if not _by_id.has(blueprint_id):
		return null
	var placement := evaluate_placement(blueprint_id, world_position, yaw)
	if not bool(placement.valid):
		notice.emit(str(placement.reason), true)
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
	_add_placement_collider(structure, _bounds[blueprint_id], _footprints[blueprint_id])
	var ground := float(placement.ground)
	var base_offset := float(_footprints[blueprint_id].base_offset)
	structure.position = structures_root.to_local(Vector3(world_position.x, ground + base_offset, world_position.z))
	structure.rotation.y = float(placement.yaw)
	structures_root.add_child(structure)
	_built[structure.get_instance_id()] = {"id": blueprint_id, "name": blueprint.name, "cost": blueprint.cost}
	if structure.has_signal("destroyed"):
		structure.connect("destroyed", _on_built_structure_destroyed.bind(structure), CONNECT_ONE_SHOT)
	var navigation := get_tree().get_first_node_in_group("battlefield_navigation")
	if navigation != null and navigation.has_method("notify_environment_changed"):
		navigation.notify_environment_changed()
	structure_built.emit(structure)
	notice.emit("%s CONSTRUCTED • %d MATERIALS LEFT" % [blueprint.name.to_upper(), int(economy.call("get_materials")) if economy != null else 0], false)
	if economy != null and not bool(economy.call("can_afford", blueprint.cost)):
		cancel_placement()
	blueprint_changed.emit(_active_id)
	return structure

## Removes a constructed structure and refunds part of its material cost.
func demolish_structure(structure: Node3D) -> bool:
	if not is_instance_valid(structure) or structure.is_queued_for_deletion():
		return false
	if not _built.has(structure.get_instance_id()):
		return false
	var info: Dictionary = _built[structure.get_instance_id()]
	_built.erase(structure.get_instance_id())
	var refund := int(round(float(info.cost) * DEMOLITION_REFUND))
	if economy != null and refund > 0:
		economy.call("add_materials", float(refund))
	structure_demolished.emit(structure)
	var navigation := get_tree().get_first_node_in_group("battlefield_navigation")
	var parent := structure.get_parent()
	if parent != null:
		parent.remove_child(structure)
	if navigation != null and navigation.has_method("notify_environment_changed"):
		navigation.notify_environment_changed()
	structure.queue_free()
	notice.emit("%s DEMOLISHED • +%d MATERIALS" % [str(info.name).to_upper(), refund], false)
	return true

func _try_build(blueprint_id: String, world_position: Vector3) -> void:
	build_at(blueprint_id, world_position, _placement_yaw(world_position))

func _handle_demolition_click(screen_position: Vector2) -> void:
	if camera == null:
		return
	var origin := camera.project_ray_origin(screen_position)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + camera.project_ray_normal(screen_position) * camera.far)
	query.collide_with_areas = false
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		notice.emit("CLICK A CONSTRUCTED STRUCTURE TO DEMOLISH", true)
		return
	var target := _demolition_target(hit.collider as Node)
	if target == null:
		notice.emit("ONLY CONSTRUCTED STRUCTURES CAN BE DEMOLISHED", true)
		return
	demolish_structure(target)

func _demolition_target(collider: Node) -> Node3D:
	var pending := collider
	while pending != null and pending != structures_root:
		if pending is Node3D and _built.has(pending.get_instance_id()):
			return pending as Node3D
		pending = pending.get_parent()
	return null

func _on_built_structure_destroyed(structure: Node3D) -> void:
	if is_instance_valid(structure):
		_built.erase(structure.get_instance_id())

func _set_demolishing(active: bool) -> void:
	_demolishing = active
	demolition_changed.emit(_demolishing)

func _process(_delta: float) -> void:
	if _active_id.is_empty() or camera == null:
		return
	var screen_position := get_viewport().get_mouse_position()
	var hit := _raycast_terrain(screen_position)
	_ghost.visible = not hit.is_empty()
	if hit.is_empty():
		_last_valid = false
		_emit_feedback("AIM AT OPEN TERRAIN TO PLACE", false)
		return
	_last_hit = hit.position
	var yaw := _placement_yaw(_last_hit)
	if not _manual_rotation:
		_yaw = yaw
	var placement := evaluate_placement(_active_id, _last_hit, yaw)
	_last_valid = bool(placement.valid)
	var ground := float(placement.ground)
	var base_offset := float(_footprints[_active_id].base_offset)
	_ghost.global_position = Vector3(_last_hit.x, ground + base_offset if is_finite(ground) else _last_hit.y, _last_hit.z)
	_ghost.rotation.y = yaw
	_set_ghost_color(_last_valid)
	if _last_valid:
		_emit_feedback("READY • ROTATION %03d°" % roundi(fposmod(rad_to_deg(yaw), 360.0)), true)
	else:
		_emit_feedback(str(placement.reason), false)

func _emit_feedback(message: String, valid: bool) -> void:
	if message == _last_feedback and valid == _last_feedback_valid:
		return
	_last_feedback = message
	_last_feedback_valid = valid
	placement_feedback.emit(message, valid)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("build_demolish"):
		toggle_demolition()
		get_viewport().set_input_as_handled()
		return
	if _active_id.is_empty():
		if _demolishing and (event.is_action_pressed("ui_cancel") or _is_cancel_click(event)):
			cancel_demolition()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("build_rotate_left"):
		rotate_left()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("build_rotate_right"):
		rotate_right()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") or _is_cancel_click(event):
		cancel_placement()
		get_viewport().set_input_as_handled()

func _is_cancel_click(event: InputEvent) -> bool:
	if not event is InputEventMouseButton:
		return false
	var mouse := event as InputEventMouseButton
	return mouse.pressed and mouse.button_index == MOUSE_BUTTON_RIGHT

func _placement_yaw(world_position: Vector3) -> float:
	return _yaw if _manual_rotation else _yaw_for(world_position)

func _yaw_for(world_position: Vector3) -> float:
	# Face the structure away from the outpost centre. Walls end up tangent to
	# the perimeter because their long axis is local X.
	return atan2(world_position.x, world_position.z)

func _raycast_terrain(screen_position: Vector2) -> Dictionary:
	if camera == null:
		return {}
	var origin := camera.project_ray_origin(screen_position)
	return _cast_to_terrain(origin, origin + camera.project_ray_normal(screen_position) * camera.far)

func _cast_to_terrain(from: Vector3, to: Vector3) -> Dictionary:
	var space := get_world_3d().direct_space_state
	if space == null:
		return {}
	var excluded: Array[RID] = []
	for _pass in MAX_RAY_PASSES:
		var query := PhysicsRayQueryParameters3D.create(from, to, TERRAIN_LAYER | OBSTACLE_LAYER)
		query.collide_with_areas = false
		query.exclude = excluded
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return {}
		if _is_terrain_collider(hit.collider as Node):
			return hit
		var collider := hit.collider as Node
		if collider is CollisionObject3D:
			var rid := (collider as CollisionObject3D).get_rid()
			if not excluded.has(rid):
				excluded.append(rid)
		else:
			return {}
	return {}

func _terrain_height_at(x: float, z: float) -> float:
	var hit := _cast_to_terrain(Vector3(x, GROUND_RAY_TOP, z), Vector3(x, GROUND_RAY_BOTTOM, z))
	if hit.is_empty():
		return NAN
	return float(hit.position.y)

func _is_terrain_collider(node: Node) -> bool:
	var pending := node
	while pending != null:
		if pending.get_meta(Metadata.PICKING_TERRAIN, false):
			return true
		if pending is CollisionObject3D and ((pending as CollisionObject3D).collision_layer & TERRAIN_LAYER) != 0:
			return true
		pending = pending.get_parent()
	return false

func _unit_rids() -> Array[RID]:
	var result: Array[RID] = []
	if not is_inside_tree():
		return result
	var seen := {}
	for group in [&"enemies", &"allies", &"combat_units", &"enemy_models"]:
		for node in get_tree().get_nodes_in_group(group):
			if not is_instance_valid(node) or node.is_queued_for_deletion() or seen.has(node.get_instance_id()):
				continue
			seen[node.get_instance_id()] = true
			if node is CollisionObject3D:
				result.append((node as CollisionObject3D).get_rid())
			for child in node.find_children("*", "CollisionObject3D", true, false):
				result.append((child as CollisionObject3D).get_rid())
	return result

func _footprint_samples(center: Vector2, half: Vector2) -> Array[Vector2]:
	var samples: Array[Vector2] = []
	var span := maxf(half.x, half.y) * 2.0
	var count := clampi(ceili(span / 1.5) + 1, 3, 7)
	for z in count:
		for x in count:
			var tx := float(x) / float(count - 1)
			var tz := float(z) / float(count - 1)
			samples.append(Vector2(
				center.x + lerpf(-half.x, half.x, tx),
				center.y + lerpf(-half.y, half.y, tz)))
	return samples

func _blocking_name(hits: Array) -> String:
	for hit in hits:
		var pending := hit.get("collider") as Node
		while pending != null and pending != structures_root:
			if Metadata.has_display_name(pending):
				return Metadata.display_name(pending)
			pending = pending.get_parent()
	return ""

func _add_placement_collider(structure: Node3D, box: AABB, footprint: Dictionary) -> void:
	var body := StaticBody3D.new()
	body.name = "PlacementCollider"
	body.collision_layer = OBSTACLE_LAYER
	body.collision_mask = 0
	var shape_node := CollisionShape3D.new()
	shape_node.name = "Shape"
	var shape := BoxShape3D.new()
	shape.size = Vector3(
		maxf(float(footprint.half.x) * 2.0, 0.25),
		maxf(box.size.y, 0.25),
		maxf(float(footprint.half.y) * 2.0, 0.25))
	shape_node.shape = shape
	shape_node.position = Vector3(
		float(footprint.center.x),
		box.position.y + box.size.y * 0.5,
		float(footprint.center.y))
	body.add_child(shape_node)
	structure.add_child(body)

func _blueprint_bounds(scene: PackedScene) -> AABB:
	var root := scene.instantiate() as Node3D
	var parts: Array[AABB] = []
	_collect_bounds(root, Transform3D.IDENTITY, parts, true)
	var result := AABB()
	if parts.is_empty():
		result = AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)
	else:
		result = parts[0]
		for index in range(1, parts.size()):
			result = result.merge(parts[index])
	root.free()
	return result

func _blueprint_footprint(box: AABB) -> Dictionary:
	var center := Vector2((box.position.x + box.end.x) * 0.5, (box.position.z + box.end.z) * 0.5)
	var half := Vector2(box.size.x * 0.5 + PLACEMENT_MARGIN, box.size.z * 0.5 + PLACEMENT_MARGIN)
	# Models whose local origin is not at their lowest point still rest on the ground.
	return {"center": center, "half": half, "bounds": box, "base_offset": -box.position.y}

func _collect_bounds(node: Node, xform: Transform3D, parts: Array[AABB], visible: bool) -> void:
	var local := xform
	var shown := visible
	if node is Node3D:
		local = xform * (node as Node3D).transform
		shown = shown and (node as Node3D).visible
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and shown and not Metadata.selection_ignored(node):
		parts.append(local * (node as MeshInstance3D).mesh.get_aabb())
	for child in node.get_children():
		_collect_bounds(child, local, parts, shown)

func _build_ghost() -> void:
	_ghost = Node3D.new()
	_ghost.name = "BuildPreview"
	_ghost.top_level = true
	add_child(_ghost)
	_ghost_model_material = StandardMaterial3D.new()
	_ghost_model_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_model_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_model_material.albedo_color = Color(0.22, 0.95, 0.58, 0.42)
	_ghost_model_material.emission_enabled = true
	_ghost_model_material.emission = Color(0.08, 0.42, 0.24)
	_ghost_model = Node3D.new()
	_ghost_model.name = "Model"
	_ghost.add_child(_ghost_model)
	_ghost_footprint_material = StandardMaterial3D.new()
	_ghost_footprint_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_footprint_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_footprint_material.albedo_color = Color(0.22, 0.95, 0.58, 0.2)
	_ghost_footprint = MeshInstance3D.new()
	_ghost_footprint.name = "Footprint"
	_ghost_footprint.mesh = _ghost_footprint_mesh
	_ghost_footprint.material_override = _ghost_footprint_material
	_ghost_footprint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.add_child(_ghost_footprint)
	_ghost.visible = false

func _apply_ghost_blueprint(blueprint_id: String) -> void:
	var blueprint: Dictionary = _by_id[blueprint_id]
	var footprint: Dictionary = _footprints[blueprint_id]
	var half: Vector2 = footprint.half
	var center: Vector2 = footprint.center
	var base_offset := float(footprint.base_offset)
	_ghost_footprint_mesh.size = Vector3(half.x * 2.0, 0.04, half.y * 2.0)
	_ghost_footprint.position = Vector3(center.x, -base_offset + 0.03, center.y)
	_rebuild_ghost_model(blueprint.scene)
	_set_ghost_color(true)

func _rebuild_ghost_model(scene: PackedScene) -> void:
	for child in _ghost_model.get_children():
		_ghost_model.remove_child(child)
		child.free()
	var template := scene.instantiate()
	_clone_preview_meshes(template, template, _ghost_model, Transform3D.IDENTITY, true)
	template.free()

func _clone_preview_meshes(node: Node, root: Node, parent: Node3D, xform: Transform3D, visible: bool) -> void:
	var local := xform
	var shown := visible
	if node is Node3D and node != root:
		local = xform * (node as Node3D).transform
	if node is Node3D:
		shown = shown and (node as Node3D).visible
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and shown:
		var copy := MeshInstance3D.new()
		copy.name = node.name
		copy.mesh = (node as MeshInstance3D).mesh
		copy.transform = local
		copy.material_override = _ghost_model_material
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(copy)
	for child in node.get_children():
		_clone_preview_meshes(child, root, parent, local, shown)

func _set_ghost_color(valid: bool) -> void:
	var color := Color(0.22, 0.95, 0.58, 0.42) if valid else Color(1.0, 0.28, 0.18, 0.42)
	_ghost_model_material.albedo_color = color
	_ghost_model_material.emission = Color(color.r, color.g, color.b) * 0.35
	var footprint := Color(0.22, 0.95, 0.58, 0.2) if valid else Color(1.0, 0.28, 0.18, 0.2)
	_ghost_footprint_material.albedo_color = footprint
