extends "res://scripts/components/damageable_structure.gd"
## Service Crate. Extends the outpost's construction-material storage while it
## stands; the economy reads storage_capacity() from the material_storage group.

signal state_changed

const GROUP := &"material_storage"

@export var stored_capacity := 400.0

var _last_state := {}

func _enter_tree() -> void:
	super._enter_tree()
	add_to_group(GROUP)

func _ready() -> void:
	add_to_group(GROUP)
	_publish_state(true)

func storage_capacity() -> float:
	return maxf(0.0, stored_capacity) if is_alive() else 0.0

func status_text() -> String:
	if not is_alive():
		return "CRATE DESTROYED • STORAGE LOST"
	return "PROVIDING %d MATERIAL STORAGE" % roundi(storage_capacity())

func _process(_delta: float) -> void:
	_publish_state()

func _publish_state(force := false) -> void:
	var snapshot := {"status": status_text(), "health": roundi(health), "capacity": roundi(storage_capacity())}
	if force or snapshot != _last_state:
		_last_state = snapshot
		state_changed.emit()
