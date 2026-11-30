extends "res://scripts/components/damageable_structure.gd"
## Orbital strike pylon. Charges a solar beam and calls an area strike on the
## tightest cluster of hostiles inside its firing envelope.
signal state_changed
signal beam_fired
signal orbital_strike(target: Vector3, hits: int)

const ComponentStyle = preload("res://scripts/component_style.gd")
const ComponentSetup = preload("res://scripts/component_setup.gd")
const TargetQuery = preload("res://scripts/components/combat_targeting.gd")
const Geometry = preload("res://scripts/geometry_utils.gd")
const GROUP := &"sunfall_arrays"

@export var starts_enabled := true
@export var recharge_seconds := 6.0
@export_range(5.0, 120.0) var attack_range := 42.0
@export_range(2.0, 20.0) var effect_radius := 4.5
@export var beam_damage := 140.0
@export var auto_target := true
const DISCHARGE_SECONDS := 1.2
const TARGET_SCAN_MS := 200
var enabled := true
var charge := 1.0
var discharge := 0.0
var _time := 0.0
var _last_state := {}
var _last_hits := 0
var _strike_point := Vector3.ZERO
var _energy: StandardMaterial3D
var _core_rest_y := 0.0
var _target_count := 0
var _target_scanned_at := -100000

func _enter_tree() -> void:
	super._enter_tree()
	add_to_group(GROUP)

func _ready() -> void:
	add_to_group(GROUP)
	enabled = starts_enabled
	charge = 1.0 if enabled else 0.0
	_core_rest_y = $Model/SolarCore.position.y
	var copies := ComponentSetup.duplicate_matching($Model, func(material: Material) -> bool: return material.resource_name == "SolarEnergy")
	if not copies.is_empty():
		_energy = copies.values()[0] as StandardMaterial3D
	_sync_visuals()
	_publish_state(true)

func set_enabled(value: bool) -> void:
	enabled = value
	if not is_grid_operational():
		charge = 0.0
		discharge = 0.0
	_sync_visuals()
	_publish_state()

func is_power_requested() -> bool:
	return enabled

func is_grid_operational() -> bool:
	return enabled and grid_powered

func _on_grid_power_changed(_available: bool) -> void:
	if not is_grid_operational():
		discharge = 0.0
	_sync_visuals()
	_publish_state()

func effective_recharge_seconds() -> float:
	if not is_inside_tree():
		return recharge_seconds
	return recharge_seconds * SupportNetwork.cooldown_scale(get_tree(), global_position)

## Cached target count for status readouts and state snapshots. The live
## contacts list is still available for choosing a strike.
func _refresh_target_count(force := false) -> int:
	var now := Time.get_ticks_msec()
	if force or now - _target_scanned_at >= TARGET_SCAN_MS:
		_target_count = contacts_in_range().size()
		_target_scanned_at = now
	return _target_count

func contacts_in_range() -> Array[Node3D]:
	var contacts: Array[Node3D] = []
	if not is_inside_tree():
		return contacts
	for node in TargetQuery.hostile_candidates(self):
		if Geometry.flat_distance(global_position, node.global_position) <= attack_range:
			contacts.append(node)
	return contacts

## Picks the biggest cluster of hostiles and returns its centroid and members.
func _best_strike() -> Dictionary:
	var contacts := contacts_in_range()
	if contacts.is_empty():
		return {}
	var best_score := 0
	var best_center := Vector3.ZERO
	var best_members: Array[Node3D] = []
	for anchor in contacts:
		var members: Array[Node3D] = []
		var center := Vector3.ZERO
		for candidate in contacts:
			if Geometry.flat_distance(anchor.global_position, candidate.global_position) <= effect_radius:
				members.append(candidate)
				center += candidate.global_position
		if members.is_empty():
			continue
		center /= float(members.size())
		var score := members.size() * 1000 - int(Geometry.flat_distance(global_position, center))
		if score > best_score:
			best_score = score
			best_center = center
			best_members = members
	return {"center": best_center, "members": best_members}

func fire_beam() -> void:
	if not is_grid_operational() or charge < 1.0 or discharge > 0.0: return
	var strike := _best_strike() if auto_target else {}
	_last_hits = 0
	if not strike.is_empty():
		_strike_point = strike.center
		for target in strike.members:
			if not is_instance_valid(target):
				continue
			var distance := Geometry.flat_distance(_strike_point, (target as Node3D).global_position)
			var falloff := lerpf(1.0, 0.5, clampf(distance / maxf(effect_radius, 0.01), 0.0, 1.0))
			if TargetQuery.apply_damage(target, beam_damage * falloff, self) > 0.0:
				_last_hits += 1
	else:
		_strike_point = global_position
	$OrbitalBeam.global_position = _strike_point
	charge = 0.0
	discharge = DISCHARGE_SECONDS
	_sync_visuals()
	beam_fired.emit()
	orbital_strike.emit(_strike_point, _last_hits)
	_publish_state(true)

func status_text() -> String:
	if not enabled: return "ARRAY OFFLINE"
	if not grid_powered: return "NO GRID POWER • ARRAY OFFLINE"
	if discharge > 0.0: return "ORBITAL BEAM DISCHARGING • %d HIT%s" % [_last_hits, "" if _last_hits == 1 else "S"]
	if charge < 1.0: return "ACCUMULATING SOLAR FLUX • %d%%" % roundi(charge * 100.0)
	var contacts := _refresh_target_count()
	if contacts > 0:
		return "SOLAR CORE READY • %d CONTACTS IN RANGE" % contacts
	return "SOLAR CORE STABLE • NO TARGETS"

func _process(delta: float) -> void:
	_time += delta
	var operational := is_grid_operational()
	$Model/UpperHalo.rotation.y += delta * ComponentStyle.SUNFALL_HALO_SPIN * (1.0 if operational else 0.0)
	$Model/LowerHalo.rotation.y -= delta * ComponentStyle.SUNFALL_LOWER_HALO_SPIN * (1.0 if operational else 0.0)
	$Model/SolarCore.rotation.y += delta * ComponentStyle.SUNFALL_CORE_SPIN
	$Model/SolarCore.position.y = _core_rest_y + sin(_time * ComponentStyle.SUNFALL_CORE_BOB_SPEED) * ComponentStyle.SUNFALL_CORE_BOB_AMPLITUDE
	if discharge > 0.0:
		discharge = maxf(0.0, discharge - delta)
	elif operational:
		charge = move_toward(charge, 1.0, delta / maxf(.1, effective_recharge_seconds()))
	_sync_visuals()
	_publish_state()

func _publish_state(force := false) -> void:
	var snapshot := {
		"status": status_text(),
		"charge": roundi(charge * 100.0),
		"enabled": enabled,
		"discharging": discharge > 0.0,
		"hits": _last_hits,
		"targets": _refresh_target_count(),
	}
	if force or snapshot != _last_state:
		_last_state = snapshot
		state_changed.emit()

func _sync_visuals() -> void:
	var operational := is_grid_operational()
	var power := (.2 + charge * .8) if operational else .0
	if discharge > 0.0: power = 1.0
	if _energy != null:
		_energy.albedo_color = ComponentStyle.SUNFALL_ENERGY_COLOR * (ComponentStyle.SUNFALL_ENERGY_MIN + power * ComponentStyle.SUNFALL_ENERGY_RANGE)
	$Model/UpperHalo.visible = operational
	$Model/LowerHalo.visible = operational
	$SolarLight.light_energy = power * (ComponentStyle.SUNFALL_LIGHT_DISCHARGE if discharge > 0.0 else ComponentStyle.SUNFALL_LIGHT_IDLE)
	$OrbitalBeam.visible = discharge > 0.0
	var width := ComponentStyle.SUNFALL_BEAM_WIDTH + ComponentStyle.SUNFALL_BEAM_PULSE * sin(_time * ComponentStyle.SUNFALL_BEAM_SPEED)
	$OrbitalBeam.scale = Vector3(width,1,width)
