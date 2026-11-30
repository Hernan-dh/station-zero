extends "res://scripts/components/damageable_structure.gd"
## A local resonance relay. Its field accelerates the ability cooldowns of
## nearby structures and emits a visible pulse on demand.

signal state_changed
signal resonance_emitted

const ComponentStyle = preload("res://scripts/component_style.gd")
const ComponentSetup = preload("res://scripts/component_setup.gd")
const GROUP := &"aether_relays"
const POWERED_GROUP := &"power_grid"
const AFFECTED_SCAN_MS := 250

@export var starts_enabled := true
@export_range(1.0, 40.0) var acceleration_radius := 12.0
@export_range(0.1, 1.0) var cooldown_factor := 0.55

var enabled := true
var attunement := 1.0
var pulse := 0.0
var _time := 0.0
var _last_state := {}
var _gems: Array[ShaderMaterial] = []
var _crystal_rest_y := 0.0
var _satellite_rest_y := 0.0
var _affected_count := 0
var _affected_scanned_at := -100000
@onready var _crystal: Node3D = $Model/SuspendedCrystal
@onready var _satellites: Node3D = $Model/SatelliteShards
@onready var _orbit: Node3D = $Model/GoldenOrbit

func _enter_tree() -> void:
	super._enter_tree()
	add_to_group(GROUP)

func _ready() -> void:
	add_to_group(GROUP)
	enabled = starts_enabled
	attunement = 1.0 if enabled else 0.0
	_crystal_rest_y = _crystal.position.y
	_satellite_rest_y = _satellites.position.y
	var copies := ComponentSetup.duplicate_matching($Model, func(material: Material) -> bool: return material is ShaderMaterial)
	for material in copies.values():
		_gems.append(material as ShaderMaterial)
	_sync_visuals()
	_publish_state(true)

func set_enabled(value: bool) -> void:
	enabled = value
	_affected_scanned_at = -100000
	if not is_grid_operational(): pulse = 0.0
	_sync_visuals()
	_publish_state()

func is_power_requested() -> bool:
	return enabled

func is_grid_operational() -> bool:
	return enabled and grid_powered

func is_accelerating() -> bool:
	return is_grid_operational() and attunement >= 0.99

func covers_point(world_position: Vector3) -> bool:
	return is_accelerating() and global_position.distance_to(world_position) <= acceleration_radius

## Cooldown multiplier at a world position. 1.0 outside the relay field.
func cooldown_scale_at(world_position: Vector3) -> float:
	return cooldown_factor if covers_point(world_position) else 1.0

func affected_structure_count() -> int:
	if not is_accelerating() or not is_inside_tree():
		_affected_count = 0
		return 0
	var now := Time.get_ticks_msec()
	if now - _affected_scanned_at >= AFFECTED_SCAN_MS:
		_affected_count = 0
		for node in get_tree().get_nodes_in_group(POWERED_GROUP):
			if node == self or not node is Node3D or not is_instance_valid(node):
				continue
			if (node as Node3D).global_position.distance_to(global_position) <= acceleration_radius:
				_affected_count += 1
		_affected_scanned_at = now
	return _affected_count

func _on_grid_power_changed(_available: bool) -> void:
	_affected_scanned_at = -100000
	if not is_grid_operational(): pulse = 0.0
	_sync_visuals()
	_publish_state()

func emit_resonance() -> void:
	if not is_grid_operational() or attunement < 1.0 or pulse > 0.0: return
	pulse = 1.0
	resonance_emitted.emit()
	_sync_visuals()
	_publish_state()

func status_text() -> String:
	if not enabled: return "RELAY DORMANT"
	if not grid_powered: return "NO GRID POWER • RELAY OFFLINE"
	if attunement < 1.0: return "ATTUNING CRYSTAL LATTICE"
	if pulse > 0.0: return "RESONANCE TRANSMITTING"
	return "ACCELERATING %d STRUCTURES" % affected_structure_count()

func _process(delta: float) -> void:
	_time += delta
	_crystal.position.y = _crystal_rest_y + sin(_time * ComponentStyle.RELAY_CRYSTAL_BOB_SPEED) * ComponentStyle.RELAY_CRYSTAL_BOB_AMPLITUDE
	_crystal.rotation.y += delta * ComponentStyle.RELAY_CRYSTAL_SPIN * attunement
	_satellites.rotation.y -= delta * ComponentStyle.RELAY_SATELLITE_SPIN * attunement
	_satellites.position.y = _satellite_rest_y + sin(_time * ComponentStyle.RELAY_SATELLITE_BOB_SPEED + ComponentStyle.RELAY_SATELLITE_PHASE) * ComponentStyle.RELAY_SATELLITE_BOB_AMPLITUDE
	_orbit.rotation.y += delta * ComponentStyle.RELAY_ORBIT_SPIN * attunement
	attunement = move_toward(attunement, 1.0 if is_grid_operational() else 0.0, delta / ComponentStyle.RELAY_ATTUNE_TIME)
	pulse = maxf(0.0, pulse - delta / ComponentStyle.RELAY_PULSE_TIME)
	_sync_visuals()
	_publish_state()

func _publish_state(force := false) -> void:
	var snapshot := {
		"status": status_text(),
		"attunement": roundi(attunement * 100.0),
		"enabled": enabled,
		"pulsing": pulse > 0.0,
		"accelerating": is_accelerating(),
		"affected": affected_structure_count(),
		"radius": roundi(acceleration_radius),
		"factor": roundi(cooldown_factor * 100.0),
	}
	if force or snapshot != _last_state:
		_last_state = snapshot
		state_changed.emit()

func _sync_visuals() -> void:
	for gem in _gems:
		gem.set_shader_parameter("power", attunement)
		gem.set_shader_parameter("pulse", pulse)
	$AetherLight.light_energy = attunement * (ComponentStyle.RELAY_LIGHT_BASE + pulse * ComponentStyle.RELAY_LIGHT_PULSE)
	_orbit.visible = attunement > ComponentStyle.RELAY_WAVE_VISIBLE
	$ResonanceWave.visible = pulse > 0.0
	var radius := ComponentStyle.RELAY_WAVE_MIN_RADIUS + (1.0 - pulse) * ComponentStyle.RELAY_WAVE_RADIUS
	$ResonanceWave.scale = Vector3(radius, 1.0, radius)
	$ResonanceWave.position.y = ComponentStyle.RELAY_WAVE_HEIGHT + (1.0 - pulse) * ComponentStyle.RELAY_WAVE_TRAVEL
