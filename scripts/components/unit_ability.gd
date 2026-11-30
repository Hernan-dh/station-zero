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

func execute(unit: Node, target: Node3D) -> void:
	var center: Vector3 = unit.global_position
	if target != null and is_instance_valid(target):
		center = target.global_position
	var targets: Array[Node3D] = []
	if radius > 0.0:
		targets = Targeting.hostiles_in_radius(unit as Node3D, center, radius)
	elif target != null and is_instance_valid(target) and _can_affect(unit, target):
		targets.append(target)
	for victim in targets:
		if damage > 0.0 and unit.has_method("deal_damage_to"):
			unit.call("deal_damage_to", victim, damage)
		if status_effect != null and victim.has_method("add_status_effect"):
			victim.call("add_status_effect", status_effect, unit)
	if heal > 0.0 and unit.has_method("heal"):
		unit.call("heal", heal)
	if self_status_effect != null and unit.has_method("add_status_effect"):
		unit.call("add_status_effect", self_status_effect, unit)

func _can_affect(unit: Node, target: Node) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if target.is_in_group(Targeting.UNIT_GROUP):
		return Targeting.is_hostile(unit, target)
	return affects_structures
