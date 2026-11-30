extends "res://scripts/components/damageable_structure.gd"
## Solar Array. Feeds the outpost power grid while it is alive; the economy
## polls energy_output() through the shared power_grid group.

signal state_changed

const GROUP := &"solar_arrays"

var _last_state := {}

func _ready() -> void:
	add_to_group(GROUP)
	_publish_state(true)

func _enter_tree() -> void:
	super._enter_tree()
	add_to_group(GROUP)

func is_operational() -> bool:
	return is_alive()

func output() -> float:
	return energy_output() if is_alive() else 0.0

func status_text() -> String:
	if not is_alive():
		return "ARRAY DESTROYED"
	if not grid_powered:
		return "GENERATION ISOLATED FROM GRID"
	return "GENERATING %d POWER" % roundi(energy_output())

func _process(_delta: float) -> void:
	_publish_state()

func _on_grid_power_changed(_available: bool) -> void:
	_publish_state(true)

func _publish_state(force := false) -> void:
	var snapshot := {
		"status": status_text(),
		"output": roundi(output()),
		"health": roundi(health),
	}
	if force or snapshot != _last_state:
		_last_state = snapshot
		state_changed.emit()
