extends RefCounted
## Placement math for runtime construction: blueprints bounds and footprints,
## terrain sampling, validation and placement collision creation. The build
## manager keeps only catalog/UI/input orchestration.

const Layout = preload("res://scripts/world_layout.gd")
const Metadata = preload("res://scripts/metadata.gd")
const Geometry = preload("res://scripts/geometry_utils.gd")

const PLACEMENT_MARGIN := 0.35
const MAX_SLOPE := 0.5
const MAX_HEIGHT_DELTA := 1.1
const TERRAIN_LAYER := 1 << 1
const OBSTACLE_LAYER := 1 << 0
const GROUND_RAY_TOP := 80.0
const GROUND_RAY_BOTTOM := -40.0
const MAX_RAY_PASSES := 12
const TERRAIN_CACHE_STEP := 0.5
const TERRAIN_CACHE_LIMIT := 2048
const UNIT_CACHE_MS := 250

var _manager: Node3D
var _height_cache: Dictionary = {}
var _unit_rids_cache: Array[RID] = []
var _unit_rids_scanned_at := -100000

func _init(manager: Node3D) -> void:
	_manager = manager

static func bounds(scene: PackedScene) -> AABB:
	var root := scene.instantiate() as Node3D
	var parts: Array[AABB] = []
	Geometry.collect_visible_bounds(root, Transform3D.IDENTITY, parts, true)
	var result := AABB()
	if parts.is_empty():
		result = AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)
	else:
		result = parts[0]
		for index in range(1, parts.size()):
			result = result.merge(parts[index])
	root.free()
	return result

static func footprint(box: AABB) -> Dictionary:
	var center := Vector2((box.position.x + box.end.x) * 0.5, (box.position.z + box.end.z) * 0.5)
	var half := Vector2(box.size.x * 0.5 + PLACEMENT_MARGIN, box.size.z * 0.5 + PLACEMENT_MARGIN)
	# Models whose local origin is not at their lowest point still rest on the ground.
	return {"center": center, "half": half, "bounds": box, "base_offset": -box.position.y}

## Validates an oriented footprint against terrain and surrounding obstacles.
## Returns a dictionary with valid, reason, ground and yaw.
func evaluate(footprint: Dictionary, world_position: Vector3, yaw: float, use_cache := false) -> Dictionary:
	var center: Vector2 = footprint.center
	var half: Vector2 = footprint.half
	var basis := Basis(Vector3.UP, yaw)
	var locals := _footprint_samples(center, half)
	var heights: Array[float] = []
	for local in locals:
		var point := world_position + basis * Vector3(local.x, 0.0, local.y)
		if Vector2(point.x, point.z).length() > Layout.BATTLEFIELD_RADIUS - 1.0:
			return {"valid": false, "reason": "OUTSIDE BATTLEFIELD", "ground": world_position.y, "yaw": yaw}
		var height := cached_terrain_height_at(point.x, point.z) if use_cache else terrain_height_at(point.x, point.z)
		if is_nan(height):
			return {"valid": false, "reason": "PLACEMENT OFF TERRAIN", "ground": world_position.y, "yaw": yaw}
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
		return {"valid": false, "reason": "TERRAIN TOO STEEP • %d%% GRADE" % roundi(max_slope * 100.0), "ground": max_height, "yaw": yaw}
	if max_height - min_height > MAX_HEIGHT_DELTA:
		return {"valid": false, "reason": "GROUND TOO UNEVEN", "ground": max_height, "yaw": yaw}
	var ground := max_height + 0.02

	var space := _manager.get_world_3d().direct_space_state
	if space == null:
		return {"valid": false, "reason": "PHYSICS UNAVAILABLE", "ground": ground, "yaw": yaw}
	var body_height := maxf(float(footprint.bounds.size.y), 0.8)
	var shape := BoxShape3D.new()
	shape.size = Vector3(half.x * 2.0, body_height, half.y * 2.0)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = OBSTACLE_LAYER
	query.collide_with_areas = false
	var offset := basis * Vector3(center.x, 0.0, center.y)
	var query_center := Vector3(world_position.x + offset.x, ground + body_height * 0.5, world_position.z + offset.z)
	query.transform = Transform3D(basis, query_center)
	var hits := space.intersect_shape(query, 32)
	if not hits.is_empty():
		var blocker := _blocking_name(hits)
		var reason := "BLOCKED BY OBSTACLE" if blocker.is_empty() else "BLOCKED BY %s" % blocker.to_upper()
		return {"valid": false, "reason": reason, "ground": ground, "yaw": yaw}
	# Units may have no physics body; their occupied footprint still blocks
	# construction. Also cover structures whose picking shapes are sparse.
	for group in [&"combat_units", &"enemies", &"allies", &"damageable_structures"]:
		for node in _manager.get_tree().get_nodes_in_group(group):
			if not node is Node3D or node.is_queued_for_deletion():
				continue
			if node.has_method("is_alive") and not node.is_alive():
				continue
			var occupied := Geometry.node_aabb(node)
			if occupied.size.length_squared() < 0.001:
				occupied = AABB(node.global_position - Vector3(0.4, 0, 0.4), Vector3(0.8, 1, 0.8))
			var local_box := Transform3D(basis, Vector3(world_position.x, 0, world_position.z)).affine_inverse() * occupied
			if local_box.position.x < center.x + half.x and local_box.end.x > center.x - half.x and local_box.position.z < center.y + half.y and local_box.end.z > center.y - half.y:
				return {"valid": false, "reason": "FOOTPRINT OCCUPIED", "ground": ground, "yaw": yaw}
	return {"valid": true, "reason": "", "ground": ground, "yaw": yaw}

static func add_collider(structure: Node3D, box: AABB, footprint: Dictionary) -> void:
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

func raycast_terrain(camera: Camera3D, screen_position: Vector2) -> Dictionary:
	if camera == null:
		return {}
	var origin := camera.project_ray_origin(screen_position)
	return _cast_to_terrain(origin, origin + camera.project_ray_normal(screen_position) * camera.far)

func raycast(camera: Camera3D, screen_position: Vector2, mask := 0xFFFFFFFF) -> Dictionary:
	if camera == null:
		return {}
	var origin := camera.project_ray_origin(screen_position)
	var to := origin + camera.project_ray_normal(screen_position) * camera.far
	var query := PhysicsRayQueryParameters3D.create(origin, to, mask)
	query.collide_with_areas = false
	return camera.get_world_3d().direct_space_state.intersect_ray(query)

func terrain_height_at(x: float, z: float) -> float:
	var hit := _cast_to_terrain(Vector3(x, GROUND_RAY_TOP, z), Vector3(x, GROUND_RAY_BOTTOM, z))
	if hit.is_empty():
		return NAN
	return float(hit.position.y)

## Preview-only terrain lookup. Static ground is sampled on a small quantised
## grid, so a moving ghost does not issue the same footprint rays every frame.
func cached_terrain_height_at(x: float, z: float) -> float:
	var key := Vector2i(roundi(x / TERRAIN_CACHE_STEP), roundi(z / TERRAIN_CACHE_STEP))
	if _height_cache.has(key):
		return float(_height_cache[key])
	if _height_cache.size() >= TERRAIN_CACHE_LIMIT:
		_height_cache.clear()
	var height := terrain_height_at(float(key.x) * TERRAIN_CACHE_STEP, float(key.y) * TERRAIN_CACHE_STEP)
	_height_cache[key] = height
	return height

func _cast_to_terrain(from: Vector3, to: Vector3) -> Dictionary:
	var space := _manager.get_world_3d().direct_space_state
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

func _is_terrain_collider(node: Node) -> bool:
	var pending := node
	while pending != null:
		if pending.get_meta(Metadata.PICKING_TERRAIN, false):
			return true
		if pending is CollisionObject3D and ((pending as CollisionObject3D).collision_layer & TERRAIN_LAYER) != 0:
			return true
		pending = pending.get_parent()
	return false

func unit_rids(use_cache := false) -> Array[RID]:
	if use_cache:
		var now := Time.get_ticks_msec()
		if now - _unit_rids_scanned_at < UNIT_CACHE_MS:
			return _unit_rids_cache
		_unit_rids_scanned_at = now
	var result: Array[RID] = []
	if _manager.is_inside_tree():
		var seen := {}
		for group in [&"enemies", &"allies", &"combat_units", &"enemy_models"]:
			for node in _manager.get_tree().get_nodes_in_group(group):
				if not is_instance_valid(node) or node.is_queued_for_deletion() or seen.has(node.get_instance_id()):
					continue
				seen[node.get_instance_id()] = true
				Geometry.collect_collision_rids(node, result, {})
	if use_cache:
		_unit_rids_cache = result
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
		while pending != null and pending != _manager.get("structures_root"):
			if Metadata.has_display_name(pending):
				return Metadata.display_name(pending)
			pending = pending.get_parent()
	return ""
