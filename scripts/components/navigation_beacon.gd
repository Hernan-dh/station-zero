extends "res://scripts/components/damageable_structure.gd"
## Owns beacon emission, detection and animation; UI observes state_changed.
## A powered beacon detects approaching enemies and feeds their coordinates to
## Arc Launchers as an extended targeting uplink.

signal state_changed

const ComponentStyle = preload("res://scripts/component_style.gd")
const ComponentSetup = preload("res://scripts/component_setup.gd")
const GROUP := &"navigation_beacons"
const ENEMY_GROUP := &"enemies"

@export_range(2.0, 120.0) var detection_radius := 38.0
@export_range(0.0, 2.0) var tracking_range_bonus := 0.35

var _enabled := true
var _time := 0.0
var _last_state := {}
var _materials: Array[StandardMaterial3D] = []
var _halos: Array[MeshInstance3D] = []
@onready var _crystal: Node3D = $Model/Crystal
@onready var _crystal_rest_height: float = _crystal.position.y

func _enter_tree() -> void:
	super._enter_tree()
	add_to_group(GROUP)

func _ready() -> void:
	add_to_group(GROUP)
	# Each beacon owns its energy materials; switching it off must not dim
	# the habitat or another instance that uses the same cyan resource.
	var copies := ComponentSetup.duplicate_matching($Model, func(material: Material) -> bool: return material is StandardMaterial3D and material.emission_enabled)
	for material in copies.values():
		_materials.append(material as StandardMaterial3D)
	for part in $Model.find_children("*", "MeshInstance3D", true, false):
		if "Halo" in part.name:
			_halos.append(part)
	set_enabled(_enabled)

func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	_apply_power_state()
	_publish_state(true)

func is_enabled() -> bool:
	return _enabled

func is_power_requested() -> bool:
	return _enabled

func is_active() -> bool:
	return _enabled and grid_powered

func detects_point(world_position: Vector3) -> bool:
	return is_active() and global_position.distance_squared_to(world_position) <= detection_radius * detection_radius

## Detected hostile actors currently inside the beacon's detection radius.
func get_detected_contacts() -> Array[Node3D]:
	var contacts: Array[Node3D] = []
	if not is_active() or not is_inside_tree():
		return contacts
	for node in get_tree().get_nodes_in_group(ENEMY_GROUP):
		if not node is Node3D or not is_instance_valid(node) or node.is_queued_for_deletion():
			continue
		if node.has_method("is_alive") and not bool(node.call("is_alive")):
			continue
		if detects_point((node as Node3D).global_position):
			contacts.append(node as Node3D)
	return contacts

func nearest_contact_distance() -> float:
	var nearest := INF
	for contact in get_detected_contacts():
		nearest = minf(nearest, global_position.distance_to(contact.global_position))
	return nearest

func status_text() -> String:
	if not _enabled:
		return "BEACON STANDBY • DETECTION OFF"
	if not grid_powered:
		return "NO GRID POWER • DETECTION OFFLINE"
	var count := get_detected_contacts().size()
	if count > 0:
		return "TRACKING %d CONTACT%s • UPLINK ACTIVE" % [count, "" if count == 1 else "S"]
	return "SCANNING • NO CONTACTS"

func _on_grid_power_changed(_available: bool) -> void:
	_apply_power_state()
	_publish_state(true)

func _apply_power_state() -> void:
	var active := is_active()
	for mat in _materials:
		mat.emission_enabled = active
	for halo in _halos:
		halo.visible = active

func _process(delta: float) -> void:
	if is_active():
		_time += delta
		_crystal.rotation.y += delta * ComponentStyle.BEACON_SPIN
		_crystal.position.y = _crystal_rest_height + sin(_time * ComponentStyle.BEACON_BOB_SPEED) * ComponentStyle.BEACON_BOB_AMPLITUDE
	_publish_state()

func _publish_state(force := false) -> void:
	var snapshot := {
		"status": status_text(),
		"contacts": get_detected_contacts().size(),
		"enabled": _enabled,
		"powered": grid_powered,
		"radius": roundi(detection_radius),
	}
	if force or snapshot != _last_state:
		_last_state = snapshot
		state_changed.emit()
