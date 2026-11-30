extends Node3D

signal health_changed(current: float, maximum: float)
signal damaged(amount: float, current: float)
signal destroyed
signal power_availability_changed(available: bool)

const NAV_GROUP := &"battlefield_navigation"
const DAMAGEABLE_GROUP := &"damageable_structures"
const POWER_GROUP := &"power_grid"
const Faction = preload("res://scripts/components/combat_faction.gd")
const SupportNetwork = preload("res://scripts/components/support_network.gd")

@export var faction: StringName = Faction.ALLY
@export var max_health := 200.0
@export var health := 200.0
@export var remove_on_destroy := true
@export var energy_generation := 0.0
@export var energy_use := 0.0
@export var power_priority := 10.0

var grid_powered := true
var _destroyed := false

func _enter_tree() -> void:
	add_to_group(POWER_GROUP)
	initialize_health()

func initialize_health() -> void:
	var structure := _structure_node()
	if structure != null and is_instance_valid(structure):
		structure.add_to_group(DAMAGEABLE_GROUP)
	_ensure_health()

func _structure_node() -> Node3D:
	return get_parent() as Node3D

func get_faction() -> StringName:
	return Faction.normalize(faction)

func set_faction(value: StringName) -> void:
	faction = Faction.normalize(value)

func get_aim_position() -> Vector3:
	return global_position + Vector3.UP * 0.6

func get_energy_use() -> float:
	return maxf(energy_use, 0.0)

func get_power_priority() -> float:
	return power_priority

func is_grid_powered() -> bool:
	return grid_powered

## Energy generated per second by this structure while it is alive.
func energy_output() -> float:
	if not is_alive():
		return 0.0
	return maxf(energy_generation, 0.0)

## Energy drawn per second while the operator has requested the structure on.
func energy_demand() -> float:
	if not is_alive() or not is_power_requested():
		return 0.0
	return maxf(energy_use, 0.0)

## Components that can be switched off override this with their requested state.
func is_power_requested() -> bool:
	return true

## The economy calls this when the grid can or cannot supply the requested load.
func set_grid_power(available: bool) -> void:
	if grid_powered == available:
		return
	grid_powered = available
	_on_grid_power_changed(available)
	power_availability_changed.emit(available)

func _on_grid_power_changed(_available: bool) -> void:
	pass

func _ensure_health() -> void:
	max_health = maxf(max_health, 1.0)
	health = clampf(health, 0.0, max_health)

func take_damage(amount: float, _source: Node = null) -> void:
	if _destroyed or not is_finite(amount) or amount <= 0.0:
		return
	_ensure_health()
	var structure := _structure_node()
	var structural := amount
	if structure != null and is_instance_valid(structure) and is_inside_tree():
		structural = SupportNetwork.absorb_damage(get_tree(), self, amount, _damage_point(structure))
	if structural <= 0.0:
		# A shield generator covered the whole hit; the structure is untouched.
		damaged.emit(amount, health)
		return
	health = maxf(0.0, health - structural)
	health_changed.emit(health, max_health)
	damaged.emit(structural, health)
	if health <= 0.0:
		_destroy()

func _damage_point(structure: Node) -> Vector3:
	if structure is Node3D:
		return (structure as Node3D).global_position + Vector3.UP * 0.6
	return Vector3.ZERO

func is_alive() -> bool:
	return not _destroyed and health > 0.0

func is_destroyed() -> bool:
	return _destroyed

func get_health() -> float:
	return health

func get_max_health() -> float:
	return max_health

func health_fraction() -> float:
	return clampf(health / maxf(max_health, 0.001), 0.0, 1.0)

func _destroy() -> void:
	if _destroyed:
		return
	_destroyed = true
	var structure := _structure_node()
	if structure != null and is_instance_valid(structure):
		structure.remove_from_group(DAMAGEABLE_GROUP)
		structure.remove_from_group(POWER_GROUP)
		_disable_structure(structure)
		var navigation: Node = get_tree().get_first_node_in_group(NAV_GROUP) if is_inside_tree() else null
		var parent := structure.get_parent()
		if remove_on_destroy and parent != null:
			parent.remove_child(structure)
		if navigation != null and navigation.has_method("notify_environment_changed"):
			navigation.notify_environment_changed()
		if remove_on_destroy:
			structure.queue_free()
	destroyed.emit()

func _disable_structure(structure: Node3D) -> void:
	structure.set_process(false)
	structure.set_physics_process(false)
	if structure is CollisionObject3D:
		var root_collision := structure as CollisionObject3D
		root_collision.collision_layer = 0
		root_collision.collision_mask = 0
	if structure is MeshInstance3D:
		(structure as MeshInstance3D).visible = false
	for body in structure.find_children("*", "CollisionObject3D", true, false):
		var collision := body as CollisionObject3D
		collision.collision_layer = 0
		collision.collision_mask = 0
	for mesh in structure.find_children("*", "MeshInstance3D", true, false):
		(mesh as MeshInstance3D).visible = false
