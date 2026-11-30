extends "res://scripts/components/damageable_structure.gd"
## Habitat core. The central objective of the base-defense loop: it anchors the
## navigation goal, ends the run when destroyed, and can be repaired with
## construction materials while it stands.

signal state_changed
signal repaired(amount: float)

const GROUP := &"habitat"
const ECONOMY_GROUP := &"economy"

@export var repair_cost_per_health := 0.4
@export_range(0.01, 1.0) var repair_fraction := 0.25

var _last_state := {}

func _enter_tree() -> void:
	super._enter_tree()
	add_to_group(GROUP)

func _ready() -> void:
	add_to_group(GROUP)
	_publish_state(true)

func is_operational() -> bool:
	return is_alive()

func missing_health() -> float:
	return maxf(0.0, max_health - health)

func repair_cost_for(amount: float) -> int:
	return ceili(maxf(0.0, amount) * maxf(0.0, repair_cost_per_health))

## Integrity restored by one repair action, before clamping to missing health.
func repair_amount() -> float:
	return max_health * clampf(repair_fraction, 0.01, 1.0)

## Spends materials to restore integrity. Returns the health actually restored.
func repair(amount: float) -> float:
	if not is_alive() or amount <= 0.0:
		return 0.0
	var restored := minf(amount, missing_health())
	if restored <= 0.0:
		return 0.0
	var economy := _economy()
	if economy == null:
		return 0.0
	var cost := repair_cost_for(restored)
	if not bool(economy.call("spend", float(cost))):
		return 0.0
	health = minf(max_health, health + restored)
	health_changed.emit(health, max_health)
	repaired.emit(restored)
	_publish_state(true)
	return restored

func _economy() -> Node:
	var node := get_tree().get_first_node_in_group(ECONOMY_GROUP)
	return node if node != null and is_instance_valid(node) else null

func status_text() -> String:
	if not is_alive():
		return "HABITAT DESTROYED"
	if health_fraction() <= 0.35:
		return "CRITICAL INTEGRITY • REPAIR NOW"
	if health < max_health:
		return "DAMAGED • REPAIRS AVAILABLE"
	return "CENTRAL OBJECTIVE SECURE"

func _process(_delta: float) -> void:
	_publish_state()

func _publish_state(force := false) -> void:
	var snapshot := {
		"status": status_text(),
		"health": roundi(health),
		"maximum": roundi(max_health),
		"cost": repair_cost_for(missing_health()),
	}
	if force or snapshot != _last_state:
		_last_state = snapshot
		state_changed.emit()
