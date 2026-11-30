extends "res://scripts/components/damageable_structure.gd"
## Fortification. A destructible physical barrier that blocks ground routes on
## the navigation grid until enemies break through it.

signal state_changed

const GROUP := &"fortifications"

var _last_state := {}

func _enter_tree() -> void:
	super._enter_tree()
	add_to_group(GROUP)
	add_to_group("structures")
	add_to_group("defenses")

func _ready() -> void:
	add_to_group(GROUP)
	_publish_state(true)

func is_barrier() -> bool:
	return is_alive() and health > 0.0

func integrity_percent() -> int:
	return roundi(health_fraction() * 100.0)

func status_text() -> String:
	if not is_alive():
		return "BREACHED • ROUTE OPEN"
	return "BARRIER HOLDING • %d%%" % integrity_percent()

func _process(_delta: float) -> void:
	_publish_state()

func _publish_state(force := false) -> void:
	var snapshot := {"status": status_text(), "health": roundi(health), "maximum": roundi(max_health)}
	if force or snapshot != _last_state:
		_last_state = snapshot
		state_changed.emit()
