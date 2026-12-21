extends Resource

const Targeting = preload("res://scripts/components/combat_targeting.gd")

@export var id: StringName = &"ability"
@export var display_name := ""
@export_range(0.0, 120.0) var cooldown := 6.0
@export_range(0.0, 120.0) var range := 6.0
@export var damage := 0.0
@export_range(0.0, 30.0) var radius := 0.0
@export var heal := 0.0
@export var requires_target := true
@export var affects_structures := true
@export var status_effect: Resource
@export var self_status_effect: Resource
@export_range(1, 12) var chain_count := 0
@export_range(0.0, 30.0) var chain_radius := 0.0
@export_range(0.0, 1.0) var chain_damage_falloff := 0.8

## Targets affected by the last execute() call. The owning unit can use this to
## draw an effect through the whole chain, not just from the caster to the end.
var last_targets: Array[Node3D] = []

func execute(unit: Node, target: Node3D) -> void:
	var center: Vector3 = unit.global_position
	if target != null and is_instance_valid(target):
		center = target.global_position
	var targets: Array[Node3D] = []
	var chained := chain_count > 1 and chain_radius > 0.0
	if chained:
		targets = _chain_targets(unit as Node3D, target)
	elif radius > 0.0:
		targets = Targeting.hostile_targets_in_radius(unit as Node3D, center, radius, affects_structures)
	elif target != null and is_instance_valid(target) and _can_affect(unit, target):
		targets.append(target)
	last_targets = targets
	for index in targets.size():
		var victim := targets[index]
		var scale := pow(chain_damage_falloff, index) if chained else 1.0
		if damage > 0.0 and unit.has_method("deal_damage_to"):
			unit.call("deal_damage_to", victim, damage * scale)
		if status_effect != null and victim.has_method("add_status_effect"):
			victim.call("add_status_effect", status_effect, unit)
	if heal > 0.0 and unit.has_method("heal"):
		unit.call("heal", heal)
	if self_status_effect != null and unit.has_method("add_status_effect"):
		unit.call("add_status_effect", self_status_effect, unit)

func _chain_targets(unit: Node3D, target: Node3D) -> Array[Node3D]:
	var targets: Array[Node3D] = []
	var first := target
	if first == null or not is_instance_valid(first) or not _can_affect(unit, first):
		first = _nearest_target(unit, unit.global_position, range, targets)
	if first == null:
		return targets
	targets.append(first)
	while targets.size() < chain_count:
		var previous := targets[targets.size() - 1]
		var next := _nearest_target(unit, Targeting.aim_point(previous), chain_radius, targets)
		if next == null:
			break
		targets.append(next)
	return targets

func _nearest_target(unit: Node3D, origin: Vector3, radius: float,
		exclude: Array[Node3D]) -> Node3D:
	var nearest: Node3D
	var best := radius * radius
	for candidate in Targeting.hostile_targets_in_radius(unit, origin, radius, affects_structures):
		if exclude.has(candidate):
			continue
		var distance := origin.distance_squared_to(Targeting.aim_point(candidate))
		if distance <= best:
			best = distance
			nearest = candidate
	return nearest

func _can_affect(unit: Node, target: Node) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if target.is_in_group(Targeting.UNIT_GROUP):
		return Targeting.is_hostile(unit, target)
	return affects_structures and Targeting.is_hostile(unit, target)
