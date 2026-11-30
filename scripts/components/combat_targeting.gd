extends RefCounted

const Faction = preload("res://scripts/components/combat_faction.gd")

const UNIT_GROUP := &"combat_units"
const LEGACY_HOSTILE_GROUP := &"enemies"
const LEGACY_FRIENDLY_GROUP := &"allies"

static func faction_of(node: Node) -> StringName:
	if node == null or not is_instance_valid(node):
		return Faction.NEUTRAL
	if "faction" in node:
		return Faction.normalize(node.get("faction"))
	if node.is_in_group(LEGACY_HOSTILE_GROUP):
		return Faction.ENEMY
	if node.is_in_group(LEGACY_FRIENDLY_GROUP):
		return Faction.ALLY
	return Faction.NEUTRAL

static func is_alive(node: Node) -> bool:
	if node == null or not is_instance_valid(node) or node.is_queued_for_deletion():
		return false
	if not node.is_inside_tree():
		return false
	if node.has_method("is_alive"):
		return bool(node.call("is_alive"))
	return node.has_method("take_damage")

static func is_hostile(source: Node, candidate: Node) -> bool:
	if candidate == null or not is_instance_valid(candidate):
		return false
	return Faction.are_hostile(faction_of(source), faction_of(candidate))

static func aim_point(node: Node3D) -> Vector3:
	if node == null or not is_instance_valid(node):
		return Vector3.ZERO
	if node.has_method("get_aim_position"):
		return node.call("get_aim_position")
	return node.global_position

static func distance_between(source: Node3D, target: Node3D) -> float:
	if source == null or target == null:
		return INF
	return aim_point(source).distance_to(aim_point(target))

static func candidates(tree: SceneTree) -> Array[Node3D]:
	var found: Array[Node3D] = []
	if tree == null:
		return found
	var seen := {}
	for group in [UNIT_GROUP, LEGACY_HOSTILE_GROUP, LEGACY_FRIENDLY_GROUP]:
		for node in tree.get_nodes_in_group(group):
			if not node is Node3D or seen.has(node.get_instance_id()):
				continue
			seen[node.get_instance_id()] = true
			found.append(node as Node3D)
	return found

static func nearest_hostile(source: Node3D, origin: Vector3, max_distance := INF) -> Node3D:
	if source == null or not source.is_inside_tree():
		return null
	var nearest: Node3D
	var best := max_distance * max_distance
	for candidate in candidates(source.get_tree()):
		if candidate == source or not is_alive(candidate) or not is_hostile(source, candidate):
			continue
		if not candidate.has_method("take_damage"):
			continue
		var distance := origin.distance_squared_to(aim_point(candidate))
		if distance <= best:
			best = distance
			nearest = candidate
	return nearest

static func hostiles_in_radius(source: Node3D, center: Vector3, radius: float) -> Array[Node3D]:
	var found: Array[Node3D] = []
	if source == null or not source.is_inside_tree() or radius <= 0.0:
		return found
	var limit := radius * radius
	for candidate in candidates(source.get_tree()):
		if candidate == source or not is_alive(candidate) or not is_hostile(source, candidate):
			continue
		if not candidate.has_method("take_damage"):
			continue
		if center.distance_squared_to(aim_point(candidate)) <= limit:
			found.append(candidate)
	return found
