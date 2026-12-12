extends RefCounted
## Shared target queries and combat rules for units, abilities and structures.
##
## Faction relationships, liveness checks, range tests, line of sight and damage
## delivery all live here so every attacker behaves the same way regardless of
## whether it is an allied construct, an enemy creature or an outpost turret.

const Faction = preload("res://scripts/components/combat_faction.gd")
const Geometry = preload("res://scripts/geometry_utils.gd")
const StructureHealthScript = preload("res://scripts/components/structure_health.gd")
const DamageableStructureScript = preload("res://scripts/components/damageable_structure.gd")

const UNIT_GROUP := &"combat_units"
const LEGACY_HOSTILE_GROUP := &"enemies"
const LEGACY_FRIENDLY_GROUP := &"allies"
const STRUCTURE_GROUP := &"damageable_structures"
const UNIT_GROUPS := [UNIT_GROUP, LEGACY_HOSTILE_GROUP, LEGACY_FRIENDLY_GROUP]

static func faction_of(node: Node) -> StringName:
	if node == null or not is_instance_valid(node):
		return Faction.NEUTRAL
	if "faction" in node:
		return Faction.normalize(node.get("faction"))
	if node.is_in_group(LEGACY_HOSTILE_GROUP):
		return Faction.ENEMY
	if node.is_in_group(LEGACY_FRIENDLY_GROUP):
		return Faction.ALLY
	if node.is_in_group(STRUCTURE_GROUP):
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
	if candidate == null or not is_instance_valid(candidate) or candidate == source:
		return false
	return Faction.are_hostile(faction_of(source), faction_of(candidate))

static func is_damageable(node: Node) -> bool:
	return node != null and is_instance_valid(node) and node.has_method("take_damage")

static func aim_point(node: Node3D) -> Vector3:
	if node == null or not is_instance_valid(node):
		return Vector3.ZERO
	if node.has_method("get_aim_position"):
		return node.call("get_aim_position")
	return node.global_position

## Attack ranges are measured centre-to-centre between units, but to the wall
## of a building. Otherwise a melee unit stopped at the Habitat footprint could
## never reach the centre of a large structure.
static func distance_between(source: Node3D, target: Node3D) -> float:
	if source == null or target == null:
		return INF
	if is_structure(target):
		return structure_distance(target, source.global_position)
	return aim_point(source).distance_to(aim_point(target))

static func is_structure(node: Node) -> bool:
	return node != null and is_instance_valid(node) and node.is_in_group(STRUCTURE_GROUP)

static func structure_distance(structure: Node3D, world: Vector3) -> float:
	return Geometry.structure_distance(structure, world)

## Every actor or structure that can be considered as a target. Structures are
## opt-in so unit-only effects (like the Mire Brute's vapor) stay harmless to
## buildings, while abilities and objective attacks can include them.
static func candidates(tree: SceneTree, include_structures := false) -> Array[Node3D]:
	var found: Array[Node3D] = []
	if tree == null:
		return found
	var seen := {}
	for group in UNIT_GROUPS:
		_collect_group(tree, group, found, seen)
	if include_structures:
		_collect_group(tree, STRUCTURE_GROUP, found, seen)
	return found

static func hostile_candidates(source: Node3D, include_structures := false) -> Array[Node3D]:
	var found: Array[Node3D] = []
	if source == null or not source.is_inside_tree():
		return found
	for candidate in candidates(source.get_tree(), include_structures):
		if not is_alive(candidate) or not is_damageable(candidate):
			continue
		if not is_hostile(source, candidate):
			continue
		found.append(candidate)
	return found

static func nearest_hostile(source: Node3D, origin: Vector3, max_distance := INF,
		include_structures := false, require_line_of_sight := false) -> Node3D:
	if source == null or not source.is_inside_tree():
		return null
	var nearest: Node3D
	var best := max_distance * max_distance
	for candidate in hostile_candidates(source, include_structures):
		if candidate.has_method("has_status_effect") and candidate.has_status_effect(&"borrowed_shade"):
			continue
		var distance := origin.distance_squared_to(aim_point(candidate))
		if distance > best:
			continue
		if require_line_of_sight and not has_line_of_sight(source, candidate):
			continue
		best = distance
		nearest = candidate
	return nearest

static func hostiles_in_radius(source: Node3D, center: Vector3, radius: float,
		include_structures := false, require_line_of_sight := false) -> Array[Node3D]:
	var found: Array[Node3D] = []
	if source == null or not source.is_inside_tree() or radius <= 0.0:
		return found
	var limit := radius * radius
	for candidate in hostile_candidates(source, include_structures):
		if center.distance_squared_to(aim_point(candidate)) > limit:
			continue
		if require_line_of_sight and not has_line_of_sight(source, candidate):
			continue
		found.append(candidate)
	return found

## Hostile targets for area abilities. Structures are only included when the
## ability explicitly opts in, so area effects that are meant for units alone
## remain harmless to buildings.
static func hostile_targets_in_radius(source: Node3D, center: Vector3, radius: float,
		include_structures := false, require_line_of_sight := false) -> Array[Node3D]:
	return hostiles_in_radius(source, center, radius, include_structures, require_line_of_sight)

## Ray checks used by ranged units and turrets. Actor collision bodies are
## ignored so units do not shield each other; terrain, walls and buildings still
## block the shot. `from_point` lets a turret trace from its muzzle instead of
## its origin.
static func has_line_of_sight(source: Node3D, target: Node3D, from_point: Variant = null) -> bool:
	if source == null or not is_instance_valid(source) or not source.is_inside_tree():
		return false
	if target == null or not is_instance_valid(target):
		return false
	var world := source.get_world_3d()
	if world == null:
		return true
	var space := world.direct_space_state
	if space == null:
		return true
	var start: Vector3 = aim_point(source) if from_point == null else from_point as Vector3
	var query := PhysicsRayQueryParameters3D.create(start, aim_point(target))
	query.collide_with_areas = false
	query.exclude = _sight_exclusions(source, target)
	return space.intersect_ray(query).is_empty()

## Delivers damage through the common health contract. Health-bearing scripts
## receive the attacker as the source; small legacy targets that only expose
## take_damage(amount) still keep working.
static func apply_damage(target: Node, amount: float, source: Node = null) -> float:
	if target == null or not is_instance_valid(target):
		return 0.0
	if not is_finite(amount) or amount <= 0.0:
		return 0.0
	if not target.has_method("take_damage"):
		return 0.0
	var before := _health_of(target)
	var result: Variant
	if target.has_method("get_faction") or target.get_script() == null:
		result = target.call("take_damage", amount, source)
	else:
		result = target.call("take_damage", amount)
	if result is float or result is int:
		return maxf(0.0, float(result))
	# Structure health exposes the remaining health rather than a return value;
	# the actual drop also accounts for shield absorption and rejection.
	var after := _health_of(target)
	if not is_nan(before) and not is_nan(after):
		return maxf(0.0, before - after)
	return amount

static func _health_of(target: Node) -> float:
	if target != null and is_instance_valid(target) and target.has_method("get_health"):
		return maxf(0.0, float(target.call("get_health")))
	return NAN

## Navigation can identify an obstacle that is not yet damageable. Add the
## standard structure health contract once, so objective attacks always have a
## valid target without duplicating health logic in the navigator.
static func ensure_damageable(target: Node3D) -> Node:
	if target == null or not is_instance_valid(target):
		return null
	if target.has_method("take_damage"):
		return target
	if target.get_script() == null:
		target.set_script(DamageableStructureScript)
		if target.has_method("initialize_health"):
			target.call("initialize_health")
		return target if target.has_method("take_damage") else null
	var existing := target.get_node_or_null("StructureHealth")
	if existing != null and existing.has_method("take_damage"):
		return existing
	var component := StructureHealthScript.new()
	component.name = "StructureHealth"
	component.max_health = 80.0
	component.health = 80.0
	target.add_child(component)
	return component

static func _collect_group(tree: SceneTree, group: StringName, found: Array[Node3D],
		seen: Dictionary) -> void:
	for node in tree.get_nodes_in_group(group):
		if not node is Node3D or seen.has(node.get_instance_id()):
			continue
		seen[node.get_instance_id()] = true
		found.append(node as Node3D)

static func _sight_exclusions(source: Node3D, target: Node3D) -> Array[RID]:
	var excluded: Array[RID] = []
	var seen := {}
	Geometry.collect_collision_rids(source, excluded, seen)
	Geometry.collect_collision_rids(target, excluded, seen)
	if source.is_inside_tree():
		for node in source.get_tree().get_nodes_in_group(UNIT_GROUP):
			if node is Node3D:
				Geometry.collect_collision_rids(node, excluded, seen)
	return excluded

static func covered_by_shadow(unit: Node3D) -> bool:
	if not is_instance_valid(unit) or not unit.is_inside_tree():
		return false
	for skater in unit.get_tree().get_nodes_in_group("gloam_skaters"):
		if is_instance_valid(skater) and not skater.is_queued_for_deletion() and skater.covers_unit(unit):
			return true
	return false
