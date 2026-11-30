extends "res://scripts/components/damageable_structure.gd"
## Communications Antenna. Extends the Communications Array's intel coverage:
## every powered antenna adds one extra wave of advance warning.

signal state_changed

const GROUP := &"comms_antennas"

@export var coverage_levels := 1

var _last_state := {}

func _enter_tree() -> void:
	super._enter_tree()
	add_to_group(GROUP)

func _ready() -> void:
	add_to_group(GROUP)
	_publish_state(true)

func is_power_requested() -> bool:
	return true

func is_operational() -> bool:
	return is_alive() and grid_powered

func coverage() -> int:
	return maxi(0, coverage_levels) if is_operational() else 0

func status_text() -> String:
	if not is_alive():
		return "ANTENNA DESTROYED"
	if not grid_powered:
		return "NO GRID POWER • UPLINK OFFLINE"
	return "UPLINK ONLINE • +%d WAVE INTEL" % coverage()

func _on_grid_power_changed(_available: bool) -> void:
	_publish_state(true)

func _process(_delta: float) -> void:
	_publish_state()

func _publish_state(force := false) -> void:
	var snapshot := {"status": status_text(), "coverage": coverage(), "powered": grid_powered}
	if force or snapshot != _last_state:
		_last_state = snapshot
		state_changed.emit()
