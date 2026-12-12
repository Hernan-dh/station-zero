extends RefCounted
## Cross-structure support links used by the base-defense abilities.
##
## Shield generators absorb incoming hits aimed at nearby allied structures,
## and Aether Relays shorten the cooldowns of structures inside their field.
## Components ask these helpers instead of reaching across the scene tree.

const Faction = preload("res://scripts/components/combat_faction.gd")

const SHIELD_GROUP := &"shield_generators"
const RELAY_GROUP := &"aether_relays"

## Runs a hit through every active shield covering the point and returns the
## part that reaches the protected structure.
static func absorb_damage(tree: SceneTree, receiver: Node, amount: float, world_position: Vector3) -> float:
	if tree == null or amount <= 0.0:
		return maxf(0.0, amount)
	var remaining := amount
	for generator in tree.get_nodes_in_group(SHIELD_GROUP):
		if remaining <= 0.0:
			break
		if not is_instance_valid(generator) or generator == receiver:
			continue
		if not generator.has_method("absorb_damage") or not generator.has_method("protects_point"):
			continue
		if not shield_eligible(generator, receiver) or not bool(generator.call("protects_point", world_position)):
			continue
		remaining = float(generator.call("absorb_damage", remaining, world_position))
	return maxf(0.0, remaining)

## Multiplier applied to an ability cooldown at a world position. The strongest
## active relay wins; 1.0 means no acceleration.
static func cooldown_scale(tree: SceneTree, world_position: Vector3) -> float:
	if tree == null:
		return 1.0
	var scale := 1.0
	for relay in tree.get_nodes_in_group(RELAY_GROUP):
		if not is_instance_valid(relay) or not relay.has_method("cooldown_scale_at"):
			continue
		scale = minf(scale, float(relay.call("cooldown_scale_at", world_position)))
	return scale

## Number of active relays covering a position, for interface readouts.
static func relay_count(tree: SceneTree, world_position: Vector3) -> int:
	if tree == null:
		return 0
	var count := 0
	for relay in tree.get_nodes_in_group(RELAY_GROUP):
		if not is_instance_valid(relay) or not relay.has_method("covers_point"):
			continue
		if bool(relay.call("covers_point", world_position)):
			count += 1
	return count

## Shared by hit absorption and the shield panel's protected count.
static func shield_eligible(generator: Node, receiver: Node) -> bool:
	if not is_instance_valid(generator) or not is_instance_valid(receiver) or generator == receiver:
		return false
	var health := receiver
	if not health.has_method("get_faction"):
		for child in receiver.get_children():
			if child.has_method("get_faction") and child.has_method("is_alive"):
				health = child
				break
	if not health.has_method("get_faction") or not health.has_method("is_alive"):
		return false
	return bool(health.is_alive()) and bool(generator.is_alive()) and Faction.are_friendly(generator.get_faction(), health.get_faction())
