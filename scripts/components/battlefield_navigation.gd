extends Node3D
## Runtime navigation grid shared by every enemy type.
##
## The grid is sampled from the baked terrain colliders, then buildings and
## fortifications are subtracted by testing their own collision geometry. The
## whole traversable battlefield is represented, not just a hand-authored lane,
## and the grid is refreshed whenever an obstacle is added, removed or moved.
## Ground routes are found through reachable components; when no component
## touches the habitat, the route falls back to the structure that walls it off.

const Layout = preload("res://scripts/world_layout.gd")
const Metadata = preload("res://scripts/metadata.gd")

const NAV_GROUP := &"battlefield_navigation"
const HABITAT_GROUP := &"habitat"
const ENEMY_GROUP := &"enemies"
const ENEMY_MODEL_GROUP := &"enemy_models"
const COMBAT_UNIT_GROUP := &"combat_units"
const OBSTACLE_GROUPS := [&"navigation_obstacles", &"defensive_build_sites", &"structures", &"defenses"]
const EXCLUDED_GROUPS := [ENEMY_GROUP, ENEMY_MODEL_GROUP, COMBAT_UNIT_GROUP]
const EXCLUDED_NAMES := ["MoonSurface", "OutpostEnvironment", "CameraControls", "SelectionUI", "OutpostInterface", "Battlefield"]

const TERRAIN_LAYER := 1 << 1
const OBSTACLE_LAYER := 1 << 0
const CELL_SIZE := 1.5
const AGENT_RADIUS := 0.62
const PROBE_RADIUS := 0.8
const PROBE_HEIGHT := 0.85
const MAX_SLOPE := 0.72
const RAY_TOP := 26.0
const RAY_BOTTOM := -14.0
const GOAL_RING := 2
const REFRESH_INTERVAL := 0.6
const START_RETRIES := 20
const BAKE_CHUNK_CELLS := 900

var _gameplay_root: Node3D
var _habitat: Node3D
var _size := 0
var _columns := 0
var _rows := 0
var _origin := Vector2.ZERO
var _height := PackedFloat32Array()
var _terrain_blocked := PackedByteArray()
var _obstacle_blocked := PackedByteArray()
var _solid := PackedByteArray()
var _component := PackedInt32Array()
var _component_habitat_distance := PackedFloat32Array()
var _astar := AStarGrid2D.new()
var _blocker_cells: Dictionary = {}
var _goal_by_component: Dictionary = {}
var _enemy_rids: Array[RID] = []
var _initialized := false
var _initializing := false
var _retries := 0
var _scan_timer := REFRESH_INTERVAL
var _retry_timer := 0.0
var _signature := ""
var _version := 0

func _ready() -> void:
	add_to_group(NAV_GROUP)
	call_deferred("_initialize_async")

func is_initialized() -> bool:
	return _initialized

func get_version() -> int:
	return _version

## Lets a build system ask for an immediate refresh after placing or removing a
## defense instead of waiting for the next periodic obstacle scan.
func notify_environment_changed() -> void:
	if _initialized:
		_refresh_obstacles()

func get_habitat() -> Node3D:
	return _habitat

## Returns a route for one actor. Flying actors ignore the ground graph and fly
## straight to an attack point outside the habitat; ground actors either reach
## the habitat or receive the structure that blocks them.
func request_route(from: Vector3, flying: bool) -> Dictionary:
	if not _initialized:
		return _empty_route(null)
	if flying:
		var point := _habitat_attack_point(from, 2.2)
		var flight := PackedVector3Array([point])
		return {"path": flight, "attack_target": _habitat, "blocked": false, "destination": point}
	var from_id := _nearest_walkable(_world_to_cell(from), 18)
	if from_id.x < 0:
		return _empty_route(null)
	var component := _component[_index(from_id)]
	if _goal_by_component.has(component):
		var goal := _closest_cell(_goal_by_component[component], from_id)
		var cells := _astar.get_id_path(from_id, goal)
		if not cells.is_empty():
			return {
				"path": _cells_to_points(cells, from),
				"attack_target": _habitat,
				"blocked": false,
				"destination": _cell_center(goal),
			}

	var blocker := _find_blocker(component, from_id)
	if blocker != null:
		var attack_path := _path_to_blocker(from_id, component, blocker)
		if not attack_path.is_empty():
			return {
				"path": attack_path,
				"attack_target": blocker,
				"blocked": true,
				"destination": attack_path[attack_path.size() - 1],
			}
	return _empty_route(blocker)

## Terrain height used for ground movement and flight clearance. The cached
## bilinear sample avoids a physics query per actor per frame.
func height_at(world: Vector3) -> float:
	if _size == 0:
		return world.y
	var fx := (world.x - _origin.x) / CELL_SIZE - 0.5
	var fz := (world.z - _origin.y) / CELL_SIZE - 0.5
	var x0 := clampi(floori(fx), 0, _columns - 1)
	var z0 := clampi(floori(fz), 0, _rows - 1)
	var x1 := mini(x0 + 1, _columns - 1)
	var z1 := mini(z0 + 1, _rows - 1)
	var tx := clampf(fx - x0, 0.0, 1.0)
	var tz := clampf(fz - z0, 0.0, 1.0)
	var h00 := _height[_index(Vector2i(x0, z0))]
	var h10 := _height[_index(Vector2i(x1, z0))]
	var h01 := _height[_index(Vector2i(x0, z1))]
	var h11 := _height[_index(Vector2i(x1, z1))]
	if is_nan(h00) or is_nan(h10) or is_nan(h01) or is_nan(h11):
		return world.y
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

func is_walkable_at(world: Vector3) -> bool:
	if not _initialized:
		return true
	return _is_walkable(_world_to_cell(world))

## Altitude that clears walls along the flight route, so flyers visibly pass
## over fortifications rather than through them.
func flight_height(world: Vector3, hover: float, exclude_rids: Array[RID]) -> float:
	var ground := height_at(world)
	var space := get_world_3d().direct_space_state
	if space != null:
		var query := PhysicsRayQueryParameters3D.create(
			Vector3(world.x, RAY_TOP * 2.0, world.z), Vector3(world.x, ground - 0.5, world.z), OBSTACLE_LAYER)
		query.exclude = _enemy_rids + exclude_rids
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and hit.position.y > ground:
			return maxf(ground, hit.position.y) + maxf(hover, 0.4)
	return ground + hover

## Horizontal distance from a point to the visible footprint of a structure.
## Attack ranges should be measured to the wall, not the object's origin.
func distance_to_structure(node: Node3D, world: Vector3) -> float:
	if node == null or not is_instance_valid(node):
		return INF
	var box := _node_aabb(node)
	if box.size.x <= 0.0 and box.size.z <= 0.0:
		return flat_distance(node.global_position, world)
	var point := Vector2(world.x, world.z)
	var low := Vector2(box.position.x, box.position.z)
	var high := Vector2(box.end.x, box.end.z)
	var closest := Vector2(clampf(point.x, low.x, high.x), clampf(point.y, low.y, high.y))
	return point.distance_to(closest)

func _process(delta: float) -> void:
	if not _initialized:
		_retry_timer -= delta
		if _retry_timer <= 0.0 and not _initializing and _retries < START_RETRIES:
			_retry_timer = 0.25
			_retries += 1
			_initialize_async()
		return
	_scan_timer -= delta
	if _scan_timer > 0.0:
		return
	_scan_timer = REFRESH_INTERVAL
	var current := _signature_for(_collect_obstacle_roots())
	if current != _signature:
		_refresh_obstacles()


func _initialize_async() -> void:
	if _initialized or _initializing:
		return
	_initializing = true
	await get_tree().physics_frame
	_gameplay_root = _find_gameplay_root()
	_habitat = _find_habitat()
	if _prepare_grid():
		var sampled := await _bake_terrain_heights()
		if sampled:
			_finish_terrain_grid()
			_refresh_obstacles()
			_initialized = true
			print("Battlefield navigation ready: %dx%d cells, %d regions." % [_columns, _rows, _goal_by_component.size()])
		else:
			push_warning("Battlefield navigation is waiting for terrain collision to become available.")
	else:
		push_warning("Battlefield navigation is waiting for terrain collision to become available.")
	_initializing = false

func _find_gameplay_root() -> Node3D:
	var node: Node = self
	while node.get_parent() != null and node.get_parent() != get_tree().root:
		node = node.get_parent()
	return node as Node3D

func _find_habitat() -> Node3D:
	var grouped := get_tree().get_first_node_in_group(HABITAT_GROUP) as Node3D
	if grouped != null:
		return grouped
	for node in get_tree().get_nodes_in_group("habitat_entrances"):
		if node is Node3D:
			var parent := (node as Node3D).get_parent() as Node3D
			if parent != null:
				return parent
	for node in _gameplay_root.find_children("*", "Node3D", true, false):
		if Metadata.display_name(node) == "Habitat Core" or str(node.name) == "Habitat":
			return node as Node3D
	return _gameplay_root

func _prepare_grid() -> bool:
	if _gameplay_root == null:
		return false
	var terrain_bodies := _tag_terrain_bodies()
	if terrain_bodies <= 0:
		return false
	var half := float(Layout.BATTLEFIELD_RADIUS)
	_columns = ceili((half * 2.0) / CELL_SIZE)
	_rows = _columns
	_origin = Vector2(-half, -half)
	_size = _columns * _rows
	_height.resize(_size)
	_height.fill(NAN)
	_terrain_blocked.resize(_size)
	_terrain_blocked.fill(0)
	_obstacle_blocked.resize(_size)
	_obstacle_blocked.fill(0)
	_solid.resize(_size)
	_solid.fill(0)
	_component.resize(_size)
	_component.fill(-1)
	_collect_enemy_rids()
	return true

## Samples the baked terrain height with a coarser grid in frame-sized chunks.
## The old synchronous bake issued every ray in one frame and stalled the web
## preview; spreading the samples keeps the game responsive while navigation
## initialises, then the resulting height field is reused by every refresh.
func _bake_terrain_heights() -> bool:
	var space := get_world_3d().direct_space_state
	if space == null:
		return false
	var query := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, TERRAIN_LAYER)
	query.collide_with_areas = false
	var valid := 0
	var pending := 0
	for row in _rows:
		for column in _columns:
			var world_x := _origin.x + (column + 0.5) * CELL_SIZE
			var world_z := _origin.y + (row + 0.5) * CELL_SIZE
			query.from = Vector3(world_x, RAY_TOP, world_z)
			query.to = Vector3(world_x, RAY_BOTTOM, world_z)
			var hit := space.intersect_ray(query)
			if not hit.is_empty():
				_height[_index(Vector2i(column, row))] = hit.position.y
				valid += 1
			pending += 1
			if pending >= BAKE_CHUNK_CELLS:
				pending = 0
				await get_tree().physics_frame
	return valid >= 100

func _finish_terrain_grid() -> void:
	for row in _rows:
		for column in _columns:
			var id := Vector2i(column, row)
			var cell := _index(id)
			var height := _height[cell]
			if is_nan(height):
				_terrain_blocked[cell] = 1
				continue
			var steep := false
			for offset in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var neighbour: Vector2i = id + offset
				if not _in_bounds(neighbour):
					continue
				var other := _height[_index(neighbour)]
				if is_nan(other):
					continue
				if absf(other - height) / CELL_SIZE > MAX_SLOPE:
					steep = true
					break
			if steep:
				_terrain_blocked[cell] = 1

	_astar = AStarGrid2D.new()
	_astar.region = Rect2i(0, 0, _columns, _rows)
	_astar.cell_size = Vector2(CELL_SIZE, CELL_SIZE)
	_astar.offset = _origin
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.update()

func _tag_terrain_bodies() -> int:
	var bodies := 0
	for node in _gameplay_root.find_children("*", "StaticBody3D", true, false):
		var body := node as StaticBody3D
		if not _is_under_terrain(body):
			continue
		body.collision_layer = TERRAIN_LAYER
		body.collision_mask = 0
		bodies += 1
	return bodies

func _is_under_terrain(node: Node) -> bool:
	var pending := node
	while pending != null and pending != _gameplay_root:
		if pending.get_meta(Metadata.PICKING_TERRAIN, false):
			return true
		pending = pending.get_parent()
	return false

func _collect_enemy_rids() -> void:
	_enemy_rids.clear()
	var seen := {}
	for group in [ENEMY_GROUP, COMBAT_UNIT_GROUP]:
		for node in get_tree().get_nodes_in_group(group):
			if seen.has(node.get_instance_id()):
				continue
			seen[node.get_instance_id()] = true
			if node is CollisionObject3D:
				_enemy_rids.append((node as CollisionObject3D).get_rid())
			for child in node.find_children("*", "CollisionObject3D", true, false):
				_enemy_rids.append((child as CollisionObject3D).get_rid())

func _collect_obstacle_roots() -> Array[Node3D]:
	var result: Array[Node3D] = []
	if _gameplay_root == null:
		return result
	for child in _gameplay_root.get_children():
		_collect_obstacle_branch(child, result)
	return result

func _collect_obstacle_branch(node: Node, result: Array[Node3D]) -> void:
	if node is Node3D and _is_obstacle_candidate(node):
		result.append(node)
		return
	if _is_excluded(node):
		return
	for child in node.get_children():
		_collect_obstacle_branch(child, result)

func _is_obstacle_candidate(node: Node3D) -> bool:
	if _is_excluded(node):
		return false
	if Metadata.has_display_name(node):
		return true
	for group in OBSTACLE_GROUPS:
		if node.is_in_group(group):
			return true
	return false

func _is_excluded(node: Node) -> bool:
	if node == self:
		return true
	for group in EXCLUDED_GROUPS:
		if node.is_in_group(group):
			return true
	return str(node.name) in EXCLUDED_NAMES

func _signature_for(roots: Array[Node3D]) -> String:
	var parts := PackedStringArray()
	for node in roots:
		if is_instance_valid(node):
			parts.append("%s|%s|%d|%d" % [
				node.get_path(), var_to_str(node.global_transform),
				node.find_children("*", "MeshInstance3D", true, false).size(),
				node.find_children("*", "StaticBody3D", true, false).size()])
	return "".join(parts)

func _refresh_obstacles() -> void:
	_collect_enemy_rids()
	var roots := _collect_obstacle_roots()
	_signature = _signature_for(roots)
	_obstacle_blocked.resize(_size)
	_obstacle_blocked.fill(0)
	_blocker_cells.clear()
	var obstacle_set := {}
	var candidate_cells := {}
	var fallback: Array[Dictionary] = []
	for node in roots:
		if not is_instance_valid(node):
			continue
		obstacle_set[node] = true
		var bounds := _node_aabb(node)
		if bounds.size.x <= 0.0 or bounds.size.z <= 0.0:
			continue
		var cells := _aabb_cells(bounds)
		for cell in cells:
			candidate_cells[cell] = true
		if not _has_collision(node):
			fallback.append({"node": node, "cells": cells})

	for entry in fallback:
		for cell in entry.cells:
			_mark_obstacle(cell, entry.node)

	if not candidate_cells.is_empty():
		var shape := SphereShape3D.new()
		shape.radius = PROBE_RADIUS
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape
		query.collision_mask = OBSTACLE_LAYER
		query.collide_with_areas = false
		query.exclude = _enemy_rids
		var space := get_world_3d().direct_space_state
		if space != null:
			for cell in candidate_cells:
				var cell_id: Vector2i = cell
				var height := _height[_index(cell_id)]
				if is_nan(height):
					continue
				query.transform = Transform3D(Basis(), Vector3(
					_origin.x + (cell_id.x + 0.5) * CELL_SIZE,
					height + PROBE_HEIGHT,
					_origin.y + (cell_id.y + 0.5) * CELL_SIZE))
				var hits := space.intersect_shape(query, 8)
				for hit in hits:
					var collider := hit.get("collider") as Node
					if collider == null:
						continue
					var blocker := _obstacle_for_node(collider, obstacle_set)
					_mark_obstacle(cell, blocker)

	_update_graph()

func _has_collision(node: Node) -> bool:
	for child in node.find_children("*", "StaticBody3D", true, false):
		if child is StaticBody3D:
			return true
	return false

func _obstacle_for_node(node: Node, obstacle_set: Dictionary) -> Node:
	var pending: Node = node
	while pending != null and pending != _gameplay_root:
		if obstacle_set.has(pending):
			return pending
		pending = pending.get_parent()
	return null

func _mark_obstacle(cell: Vector2i, blocker: Node) -> void:
	if not _in_bounds(cell):
		return
	var index := _index(cell)
	_obstacle_blocked[index] = 1
	if blocker == null:
		return
	if not _blocker_cells.has(blocker):
		_blocker_cells[blocker] = []
	(_blocker_cells[blocker] as Array).append(cell)

func _update_graph() -> void:
	var topology_changed := false
	for index in _size:
		var solid := _terrain_blocked[index] == 1 or _obstacle_blocked[index] == 1
		var flag := 1 if solid else 0
		if _solid[index] == flag:
			continue
		_solid[index] = flag
		_astar.set_point_solid(_cell_from_index(index), solid)
		topology_changed = true
	if not topology_changed:
		return
	# The sampled height field is reused; only the connectivity data is rebuilt
	# after an obstacle actually changes the walkable topology.
	_rebuild_components()
	_rebuild_component_distances()
	_rebuild_goals()
	_version += 1

func _rebuild_components() -> void:
	_component.fill(-1)
	var next_component := 0
	var stack: Array[int] = []
	for start in _size:
		if _component[start] != -1 or _solid[start] == 1 or is_nan(_height[start]):
			continue
		_component[start] = next_component
		stack.clear()
		stack.append(start)
		while not stack.is_empty():
			var current: int = stack.pop_back()
			var id := _cell_from_index(current)
			for offset in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var neighbour: Vector2i = id + offset
				if not _in_bounds(neighbour):
					continue
				var near := _index(neighbour)
				if _component[near] != -1 or _solid[near] == 1 or is_nan(_height[near]):
					continue
				_component[near] = next_component
				stack.append(near)
		next_component += 1

func _rebuild_component_distances() -> void:
	var count := 0
	for value in _component:
		count = maxi(count, value + 1)
	_component_habitat_distance.resize(count)
	_component_habitat_distance.fill(INF)
	if _habitat == null or not is_instance_valid(_habitat) or not _habitat.is_inside_tree():
		return
	var habitat_id := _world_to_cell(_habitat.global_position)
	for index in _size:
		var component := _component[index]
		if component < 0 or _solid[index] == 1 or is_nan(_height[index]):
			continue
		var distance := _cell_distance_sq(_cell_from_index(index), habitat_id)
		if distance < _component_habitat_distance[component]:
			_component_habitat_distance[component] = distance

func _rebuild_goals() -> void:
	_goal_by_component.clear()
	if _habitat == null or not is_instance_valid(_habitat) or not _habitat.is_inside_tree():
		return
	var habitat_cells: Array = _blocker_cells.get(_habitat, [])
	var ring := {}
	for cell in habitat_cells:
		for z in range(-GOAL_RING, GOAL_RING + 1):
			for x in range(-GOAL_RING, GOAL_RING + 1):
				var near: Vector2i = cell + Vector2i(x, z)
				if not _in_bounds(near) or habitat_cells.has(near):
					continue
				var index := _index(near)
				if _solid[index] == 1 or is_nan(_height[index]):
					continue
				ring[near] = true
	# If a defense touches the habitat directly there may be no free ring; then
	# no component can reach the habitat and the blockers are attacked instead.
	for cell in ring:
		var component: int = _component[_index(cell)]
		if component < 0:
			continue
		if not _goal_by_component.has(component):
			_goal_by_component[component] = []
		(_goal_by_component[component] as Array).append(cell)

func _find_blocker(component: int, from_id: Vector2i) -> Node:
	var goal_components := _goal_by_component.keys()
	var has_habitat := _habitat != null and is_instance_valid(_habitat) and _habitat.is_inside_tree()
	var habitat_id := _world_to_cell(_habitat.global_position) if has_habitat else Vector2i.ZERO
	var current_distance := INF
	if component >= 0 and component < _component_habitat_distance.size():
		current_distance = _component_habitat_distance[component]
	var candidates: Array[Dictionary] = []
	var habitat_candidate: Node
	for node in _blocker_cells:
		if not is_instance_valid(node):
			continue
		var touches_enemy := false
		var touches_goal := false
		var advances := false
		var min_habitat := INF
		var min_enemy := INF
		for cell in _blocker_cells[node]:
			if has_habitat:
				min_habitat = minf(min_habitat, _cell_distance_sq(cell, habitat_id))
			min_enemy = minf(min_enemy, _cell_distance_sq(cell, from_id))
			for offset in _neighbour_offsets():
				var near: Vector2i = cell + offset
				if not _in_bounds(near):
					continue
				var other := _index(near)
				if _solid[other] == 1 or is_nan(_height[other]):
					continue
				var other_component: int = _component[other]
				if other_component == component:
					touches_enemy = true
				elif goal_components.has(other_component):
					touches_goal = true
					advances = true
				elif other_component >= 0 and other_component < _component_habitat_distance.size():
					if _component_habitat_distance[other_component] < current_distance - 0.5:
						advances = true
		if node == _habitat:
			if touches_enemy:
				habitat_candidate = node
			continue
		if not touches_enemy:
			continue
		if goal_components.is_empty():
			if not advances and has_habitat and min_habitat > GOAL_RING * GOAL_RING * 4.0:
				continue
		elif not advances:
			continue
		candidates.append({
			"node": node,
			"goal": touches_goal,
			"habitat": min_habitat,
			"enemy": min_enemy,
		})
	candidates.sort_custom(func(a, b):
		if a.goal != b.goal:
			return a.goal
		if not is_equal_approx(a.habitat, b.habitat):
			return a.habitat < b.habitat
		return a.enemy < b.enemy
	)
	for entry in candidates:
		var node: Node = entry.node
		if not _path_to_blocker(from_id, component, node).is_empty():
			return node
	if habitat_candidate != null:
		return habitat_candidate
	return null

func _path_to_blocker(from_id: Vector2i, component: int, blocker: Node) -> PackedVector3Array:
	var cells: Array = _blocker_cells.get(blocker, [])
	if cells.is_empty():
		return PackedVector3Array()
	var candidates := {}
	for cell in cells:
		for offset in _neighbour_offsets():
			var near: Vector2i = cell + offset
			if not _in_bounds(near):
				continue
			var index := _index(near)
			if _solid[index] == 1 or is_nan(_height[index]) or _component[index] != component:
				continue
			candidates[near] = _cell_distance_sq(near, from_id)
	var sorted := candidates.keys()
	sorted.sort_custom(func(a, b): return candidates[a] < candidates[b])
	var tried := 0
	for cell in sorted:
		var path := _astar.get_id_path(from_id, cell)
		if not path.is_empty():
			return _cells_to_points(path, _actor_from_point(from_id))
		tried += 1
		if tried >= 16:
			break
	return PackedVector3Array()

func _actor_from_point(id: Vector2i) -> Vector3:
	return _cell_center(id)

func _nearest_walkable(start: Vector2i, radius: int) -> Vector2i:
	if _is_walkable(start):
		return start
	for ring in range(1, radius + 1):
		for z in range(-ring, ring + 1):
			for x in range(-ring, ring + 1):
				if absi(x) != ring and absi(z) != ring:
					continue
				var candidate := start + Vector2i(x, z)
				if _is_walkable(candidate):
					return candidate
	return Vector2i(-1, -1)

func _is_walkable(id: Vector2i) -> bool:
	return _in_bounds(id) and _solid[_index(id)] == 0 and not is_nan(_height[_index(id)])

func _cells_to_points(cells: Array, from: Vector3) -> PackedVector3Array:
	var points := PackedVector3Array()
	var start_cell: Vector2i = cells[0]
	var anchor := 0
	var smoothed: Array[Vector2i] = [start_cell]
	while anchor < cells.size() - 1:
		var farthest := anchor + 1
		while farthest + 1 < cells.size() and _segment_clear(cells[anchor], cells[farthest + 1]):
			farthest += 1
		smoothed.append(cells[farthest])
		anchor = farthest
	var first := true
	for cell in smoothed:
		var point := _cell_center(cell)
		if first and flat_distance(point, from) < CELL_SIZE * 0.75:
			first = false
			continue
		first = false
		points.append(point)
	if points.is_empty():
		points.append(_cell_center(smoothed[smoothed.size() - 1]))
	return points

func _segment_clear(a: Vector2i, b: Vector2i) -> bool:
	var delta := b - a
	var steps := maxi(absi(delta.x), absi(delta.y))
	if steps == 0:
		return true
	for step in range(1, steps):
		var t := float(step) / float(steps)
		var cell := Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t)))
		if not _is_walkable(cell):
			return false
	return _is_walkable(b)

func _closest_cell(cells: Array, from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := INF
	for cell in cells:
		var distance := _cell_distance_sq(cell, from)
		if distance < best_distance:
			best_distance = distance
			best = cell
	return best

func _cell_distance_sq(a: Vector2i, b: Vector2i) -> float:
	var dx := float(a.x - b.x)
	var dz := float(a.y - b.y)
	return dx * dx + dz * dz

func _neighbour_offsets() -> Array[Vector2i]:
	return [
		Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1),
		Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1),
	]

func _habitat_attack_point(from: Vector3, clearance: float) -> Vector3:
	if _habitat == null or not is_instance_valid(_habitat) or not _habitat.is_inside_tree():
		return from
	var box := _node_aabb(_habitat)
	var centre := Vector3((box.position.x + box.end.x) * 0.5, 0.0, (box.position.z + box.end.z) * 0.5)
	var direction := Vector3(from.x - centre.x, 0.0, from.z - centre.z)
	if direction.length_squared() < 0.001:
		direction = Vector3.FORWARD
	direction = direction.normalized()
	var x := clampf(centre.x + direction.x * (box.size.x * 0.5 + clearance), box.position.x, box.end.x)
	var z := clampf(centre.z + direction.z * (box.size.z * 0.5 + clearance), box.position.z, box.end.z)
	x = centre.x + direction.x * (absf(x - centre.x) + clearance)
	z = centre.z + direction.z * (absf(z - centre.z) + clearance)
	var point := Vector3(x, 0.0, z)
	point.y = height_at(point)
	return point

func _node_aabb(node: Node3D) -> AABB:
	var result := AABB()
	var found := false
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		var instance := mesh as MeshInstance3D
		if instance.mesh == null or not instance.visible or Metadata.selection_ignored(instance):
			continue
		var bounds := instance.global_transform * instance.mesh.get_aabb()
		if not found:
			result = bounds
			found = true
		else:
			result = result.merge(bounds)
	if node is MeshInstance3D and not found:
		var instance := node as MeshInstance3D
		if instance.mesh != null:
			result = instance.global_transform * instance.mesh.get_aabb()
	return result

func _aabb_cells(bounds: AABB) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var padding := (AGENT_RADIUS + CELL_SIZE) / CELL_SIZE
	var min_id := _world_to_cell(Vector3(bounds.position.x, 0.0, bounds.position.z))
	var max_id := _world_to_cell(Vector3(bounds.end.x, 0.0, bounds.end.z))
	min_id -= Vector2i(ceili(padding), ceili(padding))
	max_id += Vector2i(ceili(padding), ceili(padding))
	for z in range(min_id.y, max_id.y + 1):
		for x in range(min_id.x, max_id.x + 1):
			var cell := Vector2i(x, z)
			if _in_bounds(cell):
				result.append(cell)
	return result

func _world_to_cell(world: Vector3) -> Vector2i:
	return Vector2i(
		floori((world.x - _origin.x) / CELL_SIZE),
		floori((world.z - _origin.y) / CELL_SIZE))

func _cell_center(id: Vector2i) -> Vector3:
	var x := _origin.x + (id.x + 0.5) * CELL_SIZE
	var z := _origin.y + (id.y + 0.5) * CELL_SIZE
	return Vector3(x, height_at(Vector3(x, 0.0, z)), z)

func _cell_from_index(index: int) -> Vector2i:
	return Vector2i(index % _columns, index / _columns)

func _index(id: Vector2i) -> int:
	return id.y * _columns + id.x

func _in_bounds(id: Vector2i) -> bool:
	return id.x >= 0 and id.y >= 0 and id.x < _columns and id.y < _rows

func _empty_route(blocker: Node) -> Dictionary:
	return {"path": PackedVector3Array(), "attack_target": blocker, "blocked": true, "destination": Vector3.ZERO}

static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
