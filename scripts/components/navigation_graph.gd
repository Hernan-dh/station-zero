extends RefCounted
## Obstacle and route half of battlefield navigation. The terrain class supplies
## the reusable height field; this class owns obstacle occupancy, connected
## components, A* connectivity, goal rings and route/blocker selection.

const Geometry = preload("res://scripts/geometry_utils.gd")
const NavigationTerrain = preload("res://scripts/components/navigation_terrain.gd")

const OBSTACLE_LAYER := 1 << 0
const AGENT_RADIUS := 0.62
const PROBE_RADIUS := 0.8
const PROBE_HEIGHT := 0.85
const GOAL_RING := 2
const MAX_PATH_BLOCKER_CANDIDATES := 16

var _terrain: NavigationTerrain
var obstacle_blocked := PackedByteArray()
var solid := PackedByteArray()
var component := PackedInt32Array()
var component_habitat_distance := PackedFloat32Array()
var astar := AStarGrid2D.new()
var blocker_cells: Dictionary = {}
var goal_by_component: Dictionary = {}
var version := 0

func _init(terrain: NavigationTerrain) -> void:
	_terrain = terrain

func setup() -> void:
	var count: int = _terrain.size
	obstacle_blocked.resize(count)
	obstacle_blocked.fill(0)
	solid.resize(count)
	solid.fill(0)
	component.resize(count)
	component.fill(-1)
	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, _terrain.columns, _terrain.rows)
	astar.cell_size = Vector2(_terrain.cell_size, _terrain.cell_size)
	astar.offset = _terrain.origin
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()

func refresh(roots: Array[Node3D], habitat, enemy_rids: Array[RID], space: PhysicsDirectSpaceState3D) -> void:
	obstacle_blocked.resize(_terrain.size)
	obstacle_blocked.fill(0)
	blocker_cells.clear()
	var obstacle_set := {}
	var candidate_cells := {}
	var fallback: Array[Dictionary] = []
	for node in roots:
		if not is_instance_valid(node):
			continue
		obstacle_set[node] = true
		var bounds := Geometry.node_aabb(node)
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
		query.exclude = enemy_rids
		if space != null:
			for cell in candidate_cells:
				var cell_id: Vector2i = cell
				var height := _terrain.height[_terrain.index(cell_id)]
				if is_nan(height):
					continue
				query.transform = Transform3D(Basis(), Vector3(
					_terrain.origin.x + (cell_id.x + 0.5) * _terrain.cell_size,
					height + PROBE_HEIGHT,
					_terrain.origin.y + (cell_id.y + 0.5) * _terrain.cell_size))
				var hits := space.intersect_shape(query, 8)
				for hit in hits:
					var collider := hit.get("collider") as Node
					if collider == null:
						continue
					var blocker := _obstacle_for_node(collider, obstacle_set)
					_mark_obstacle(cell, blocker)

	_update_graph(habitat)

func route(from: Vector3, habitat) -> Dictionary:
	var from_id := nearest_walkable(_terrain.world_to_cell(from), 18)
	if from_id.x < 0:
		return empty_route(null)
	var component_id: int = component[_terrain.index(from_id)]
	if goal_by_component.has(component_id):
		var goal := _closest_cell(goal_by_component[component_id], from_id)
		var cells := astar.get_id_path(from_id, goal)
		if not cells.is_empty():
			return {
				"path": cells_to_points(cells, from),
				"attack_target": habitat,
				"blocked": false,
				"destination": cell_center(goal),
			}
	var blocker := _find_blocker(component_id, from_id, habitat)
	if blocker != null:
		var attack_path := _path_to_blocker(from_id, component_id, blocker)
		if not attack_path.is_empty():
			return {
				"path": attack_path,
				"attack_target": blocker,
				"blocked": true,
				"destination": attack_path[attack_path.size() - 1],
			}
	return empty_route(blocker)

func is_walkable_at(world: Vector3) -> bool:
	return is_walkable(_terrain.world_to_cell(world))

func is_walkable(id: Vector2i) -> bool:
	return _terrain.in_bounds(id) and solid[_terrain.index(id)] == 0 \
		and not is_nan(_terrain.height[_terrain.index(id)])

func cell_center(id: Vector2i) -> Vector3:
	return _terrain.cell_center(id)

func nearest_walkable(start: Vector2i, radius: int) -> Vector2i:
	if is_walkable(start):
		return start
	for ring in range(1, radius + 1):
		for z in range(-ring, ring + 1):
			for x in range(-ring, ring + 1):
				if absi(x) != ring and absi(z) != ring:
					continue
				var candidate := start + Vector2i(x, z)
				if is_walkable(candidate):
					return candidate
	return Vector2i(-1, -1)

func cells_to_points(cells: Array, from: Vector3) -> PackedVector3Array:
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
		var point := cell_center(cell)
		if first and Geometry.flat_distance(point, from) < _terrain.cell_size * 0.75:
			first = false
			continue
		first = false
		points.append(point)
	if points.is_empty():
		points.append(cell_center(smoothed[smoothed.size() - 1]))
	return points

static func empty_route(blocker: Node) -> Dictionary:
	return {"path": PackedVector3Array(), "attack_target": blocker, "blocked": true, "destination": Vector3.ZERO}

func _update_graph(habitat) -> void:
	var topology_changed := false
	for cell_index in _terrain.size:
		var is_solid := _terrain.terrain_blocked[cell_index] == 1 or obstacle_blocked[cell_index] == 1
		var flag := 1 if is_solid else 0
		if solid[cell_index] == flag:
			continue
		solid[cell_index] = flag
		astar.set_point_solid(_terrain.cell_from_index(cell_index), is_solid)
		topology_changed = true
	if not topology_changed:
		return
	# The sampled height field is reused; only connectivity is rebuilt after an
	# obstacle actually changes the walkable topology.
	_rebuild_components()
	_rebuild_component_distances(habitat)
	_rebuild_goals(habitat)
	version += 1

func _rebuild_components() -> void:
	component.fill(-1)
	var next_component := 0
	var stack: Array[int] = []
	for start in _terrain.size:
		if component[start] != -1 or solid[start] == 1 or is_nan(_terrain.height[start]):
			continue
		component[start] = next_component
		stack.clear()
		stack.append(start)
		while not stack.is_empty():
			var current: int = stack.pop_back()
			var id := _terrain.cell_from_index(current)
			for offset in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var neighbour: Vector2i = id + offset
				if not _terrain.in_bounds(neighbour):
					continue
				var near := _terrain.index(neighbour)
				if component[near] != -1 or solid[near] == 1 or is_nan(_terrain.height[near]):
					continue
				component[near] = next_component
				stack.append(near)
		next_component += 1

func _rebuild_component_distances(habitat) -> void:
	var count := 0
	for value in component:
		count = maxi(count, value + 1)
	component_habitat_distance.resize(count)
	component_habitat_distance.fill(INF)
	if not _valid_habitat(habitat):
		return
	var habitat_id := _terrain.world_to_cell(habitat.global_position)
	for cell_index in _terrain.size:
		var component_id := component[cell_index]
		if component_id < 0 or solid[cell_index] == 1 or is_nan(_terrain.height[cell_index]):
			continue
		var distance := _cell_distance_sq(_terrain.cell_from_index(cell_index), habitat_id)
		if distance < component_habitat_distance[component_id]:
			component_habitat_distance[component_id] = distance

func _rebuild_goals(habitat) -> void:
	goal_by_component.clear()
	if not _valid_habitat(habitat):
		return
	var habitat_cells: Array = blocker_cells.get(habitat, [])
	var ring := {}
	for cell in habitat_cells:
		for z in range(-GOAL_RING, GOAL_RING + 1):
			for x in range(-GOAL_RING, GOAL_RING + 1):
				var near: Vector2i = cell + Vector2i(x, z)
				if not _terrain.in_bounds(near) or habitat_cells.has(near):
					continue
				var cell_index := _terrain.index(near)
				if solid[cell_index] == 1 or is_nan(_terrain.height[cell_index]):
					continue
				ring[near] = true
	# If a defense touches the habitat there may be no free ring; then no
	# component reaches it and the blockers are attacked instead.
	for cell in ring:
		var component_id: int = component[_terrain.index(cell)]
		if component_id < 0:
			continue
		if not goal_by_component.has(component_id):
			goal_by_component[component_id] = []
		(goal_by_component[component_id] as Array).append(cell)

func _find_blocker(component_id: int, from_id: Vector2i, habitat) -> Node:
	var goal_components := goal_by_component.keys()
	var has_habitat := _valid_habitat(habitat)
	var habitat_id := _terrain.world_to_cell(habitat.global_position) if has_habitat else Vector2i.ZERO
	var current_distance := INF
	if component_id >= 0 and component_id < component_habitat_distance.size():
		current_distance = component_habitat_distance[component_id]
	var candidates: Array[Dictionary] = []
	var habitat_candidate: Node
	for node in blocker_cells:
		if not is_instance_valid(node):
			continue
		var touches_enemy := false
		var touches_goal := false
		var advances := false
		var min_habitat := INF
		var min_enemy := INF
		for cell in blocker_cells[node]:
			if has_habitat:
				min_habitat = minf(min_habitat, _cell_distance_sq(cell, habitat_id))
			min_enemy = minf(min_enemy, _cell_distance_sq(cell, from_id))
			for offset in _neighbour_offsets():
				var near: Vector2i = cell + offset
				if not _terrain.in_bounds(near):
					continue
				var other := _terrain.index(near)
				if solid[other] == 1 or is_nan(_terrain.height[other]):
					continue
				var other_component: int = component[other]
				if other_component == component_id:
					touches_enemy = true
				elif goal_components.has(other_component):
					touches_goal = true
					advances = true
				elif other_component >= 0 and other_component < component_habitat_distance.size():
					if component_habitat_distance[other_component] < current_distance - 0.5:
						advances = true
		if node == habitat:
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
		if not _path_to_blocker(from_id, component_id, node).is_empty():
			return node
	if habitat_candidate != null:
		return habitat_candidate
	return null

func _path_to_blocker(from_id: Vector2i, component_id: int, blocker: Node) -> PackedVector3Array:
	var cells: Array = blocker_cells.get(blocker, [])
	if cells.is_empty():
		return PackedVector3Array()
	var candidates := {}
	for cell in cells:
		for offset in _neighbour_offsets():
			var near: Vector2i = cell + offset
			if not _terrain.in_bounds(near):
				continue
			var cell_index := _terrain.index(near)
			if solid[cell_index] == 1 or is_nan(_terrain.height[cell_index]) or component[cell_index] != component_id:
				continue
			candidates[near] = _cell_distance_sq(near, from_id)
	var sorted := candidates.keys()
	sorted.sort_custom(func(a, b): return candidates[a] < candidates[b])
	var tried := 0
	for cell in sorted:
		var path := astar.get_id_path(from_id, cell)
		if not path.is_empty():
			return cells_to_points(path, cell_center(from_id))
		tried += 1
		if tried >= MAX_PATH_BLOCKER_CANDIDATES:
			break
	return PackedVector3Array()

func _segment_clear(a: Vector2i, b: Vector2i) -> bool:
	var delta := b - a
	var steps := maxi(absi(delta.x), absi(delta.y))
	if steps == 0:
		return true
	for step in range(1, steps):
		var t := float(step) / float(steps)
		var cell := Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t)))
		if not is_walkable(cell):
			return false
	return is_walkable(b)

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

func _aabb_cells(bounds: AABB) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var padding := (AGENT_RADIUS + _terrain.cell_size) / _terrain.cell_size
	var min_id := _terrain.world_to_cell(Vector3(bounds.position.x, 0.0, bounds.position.z))
	var max_id := _terrain.world_to_cell(Vector3(bounds.end.x, 0.0, bounds.end.z))
	min_id -= Vector2i(ceili(padding), ceili(padding))
	max_id += Vector2i(ceili(padding), ceili(padding))
	for z in range(min_id.y, max_id.y + 1):
		for x in range(min_id.x, max_id.x + 1):
			var cell := Vector2i(x, z)
			if _terrain.in_bounds(cell):
				result.append(cell)
	return result

func _has_collision(node: Node) -> bool:
	for child in node.find_children("*", "StaticBody3D", true, false):
		if child is StaticBody3D:
			return true
	return false

func _obstacle_for_node(node: Node, obstacle_set: Dictionary) -> Node:
	var pending: Node = node
	while pending != null:
		if obstacle_set.has(pending):
			return pending
		pending = pending.get_parent()
	return null

func _mark_obstacle(cell: Vector2i, blocker: Node) -> void:
	if not _terrain.in_bounds(cell):
		return
	var cell_index := _terrain.index(cell)
	obstacle_blocked[cell_index] = 1
	if blocker == null:
		return
	if not blocker_cells.has(blocker):
		blocker_cells[blocker] = []
	(blocker_cells[blocker] as Array).append(cell)

func _valid_habitat(habitat) -> bool:
	return habitat != null and is_instance_valid(habitat) and habitat.is_inside_tree()

## Routes to a combat position without crossing disconnected regions.
func path_to_point(from: Vector3, destination: Vector3) -> PackedVector3Array:
	var start := nearest_walkable(_terrain.world_to_cell(from), 3)
	var goal := _terrain.world_to_cell(destination)
	if start.x < 0 or not is_walkable(goal):
		return PackedVector3Array()
	if component[_terrain.index(start)] != component[_terrain.index(goal)]:
		return PackedVector3Array()
	var cells := astar.get_id_path(start, goal)
	if cells.is_empty():
		return PackedVector3Array()
	return cells_to_points(cells, from)
