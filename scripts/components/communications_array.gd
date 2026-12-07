extends "res://scripts/components/damageable_structure.gd"
## Owns pointing state and sweep. Manual bearing changes stop the sweep.

signal state_changed

const ComponentStyle = preload("res://scripts/component_style.gd")
const GROUP := &"communications_arrays"

const MIN_BEARING := -180.0
const MAX_BEARING := 180.0
const MIN_ELEVATION := 0.0
const MAX_ELEVATION := 85.0

var _bearing := ComponentStyle.DISH_INITIAL_BEARING
var _elevation := ComponentStyle.DISH_INITIAL_ELEVATION
var _sweeping := false
var _last_state := {}
@onready var _base: Node3D = $Model/AzimuthBearing
@onready var _dish: Node3D = $Model/AzimuthBearing/ElevationHinge

func _enter_tree() -> void:
	super._enter_tree()
	add_to_group(GROUP)

func _ready() -> void:
	add_to_group(GROUP)
	_base.rotation.y = deg_to_rad(_bearing)
	_dish.rotation.x = -deg_to_rad(_elevation)
	_publish_state(true)

func is_operational() -> bool:
	return is_alive() and grid_powered

## The array is the base of the communications network. Intel is available
## while it is powered; Communications Antennas extend its coverage.
func provides_intel() -> bool:
	return is_operational()

func intel_level() -> int:
	if not provides_intel():
		return 0
	var level := 1
	for antenna in get_tree().get_nodes_in_group("comms_antennas"):
		if is_instance_valid(antenna) and antenna.has_method("coverage"):
			level += int(antenna.call("coverage"))
	return clampi(level, 1, 3)

func status_text() -> String:
	if not is_alive():
		return "ARRAY DESTROYED • INTEL LOST"
	if not grid_powered:
		return "NO GRID POWER • INTEL OFFLINE"
	if _sweeping:
		return "INTEL LINK ONLINE • SWEEPING"
	return "INTEL LINK ONLINE • WAVE DATA READY"

func set_bearing(value: float) -> void:
	_sweeping = false
	_bearing = clampf(value, MIN_BEARING, MAX_BEARING)
	_base.rotation.y = deg_to_rad(_bearing)
	_publish_state()

func get_bearing() -> float:
	return _bearing

func set_elevation(value: float) -> void:
	_elevation = clampf(value, MIN_ELEVATION, MAX_ELEVATION)
	_dish.rotation.x = -deg_to_rad(_elevation)
	_publish_state()

func get_elevation() -> float:
	return _elevation

func set_sweeping(enabled: bool) -> void:
	_sweeping = enabled
	_publish_state()

func is_sweeping() -> bool:
	return _sweeping

func is_power_requested() -> bool:
	return true

func _on_grid_power_changed(_available: bool) -> void:
	_publish_state(true)

func _process(delta: float) -> void:
	_publish_state()
	if _sweeping and grid_powered:
		_bearing = wrapf(_bearing + delta * ComponentStyle.DISH_SWEEP_SPEED, MIN_BEARING, MAX_BEARING)
		_base.rotation.y = deg_to_rad(_bearing)
		_publish_state()

func _publish_state(force := false) -> void:
	# Only the values the panel displays; the sweep no longer emits every frame.
	var snapshot := {
		"status": status_text(),
		"bearing": roundi(_bearing),
		"elevation": roundi(_elevation),
		"sweeping": _sweeping,
		"powered": grid_powered,
		"intel": intel_level(),
		"directions": incoming_directions(),
	}
	if force or snapshot != _last_state:
		_last_state = snapshot
		state_changed.emit()

func incoming_directions() -> String:
	if not provides_intel():
		return "OFFLINE"
	var director := get_tree().get_first_node_in_group("wave_director")
	if director == null:
		return "NO SIGNAL"
	return director.get_attack_directions(director.get_next_wave())
