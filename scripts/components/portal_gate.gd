extends "res://scripts/components/damageable_structure.gd"
## C2 gate activation, reinforcement summoning and resonance. An open, powered
## gate can call allied aether constructs through the aperture.

signal state_changed
signal gate_opened
signal gate_closed
signal resonance_emitted
signal reinforcements_summoned(count: int)

const ComponentStyle = preload("res://scripts/component_style.gd")
const ComponentSetup = preload("res://scripts/component_setup.gd")
const ReinforcementScript = preload("res://scripts/components/reinforcement.gd")
const PORTAL_CRYSTAL = preload("res://resources/materials/portal_crystal.tres")
const PORTAL_CORE = preload("res://resources/materials/portal_core.tres")
const SUMMON_UNITS := [
	{"id": "construct", "name": "Aether Construct", "scene": null},
	{"id": "mire_brute", "name": "Mire Brute", "scene": preload("res://scenes/mire_brute.tscn")},
	{"id": "storm_mantis", "name": "Storm Mantis", "scene": preload("res://scenes/storm_mantis.tscn")},
	{"id": "sunlance_sentinel", "name": "Sunlance Sentinel", "scene": preload("res://scenes/sunlance_sentinel.tscn")},
	{"id": "shard_swarm", "name": "Shard Swarm", "scene": preload("res://scenes/shard_swarm.tscn")},
	{"id": "phantom_reaver", "name": "Phantom Reaver", "scene": preload("res://scenes/phantom_reaver.tscn")},
	{"id": "spore_cannoneer", "name": "Spore Cannoneer", "scene": preload("res://scenes/spore_cannoneer.tscn")},
	{"id": "gloam_skater", "name": "Gloam Skater", "scene": preload("res://scenes/gloam_skater.tscn")},
	{"id": "backspool", "name": "Backspool", "scene": preload("res://scenes/backspool.tscn")},
	{"id": "votive_twins", "name": "Votive Twins", "scene": preload("res://scenes/votive_twin.tscn")},
	{"id": "lacquer_asp", "name": "Lacquer Asp", "scene": preload("res://scenes/lacquer_asp.tscn")},
]

@export var selected_unit := "construct"

const ECONOMY_GROUP := &"economy"
const DIRECTOR_GROUP := &"wave_director"

@export var starts_open := true
@export_range(.1, 20.0) var activation_time := 2.4
@export_range(0.0, 120.0) var summon_cooldown := 22.0
@export var summon_cost := 45.0
@export var squad_size := 2
@export var max_active_allies := 6
@export var auto_summon := true

var requested_open := true
var aperture := 1.0
var pulse := 0.0
var _summon_timer := 0.0
var _allies: Array[Node3D] = []
var _last_state := {}
var _vortex: ShaderMaterial
var _crystal: StandardMaterial3D
var _core: StandardMaterial3D
@onready var _surface: MeshInstance3D = $Vortex
@onready var _light: OmniLight3D = $VioletLight
@onready var _pick_shape: CollisionShape3D = $VortexPickBody/Shape
var _pick_radius := 1.0

func _ready() -> void:
	requested_open = starts_open
	aperture = 1.0 if starts_open else 0.0
	_summon_timer = summon_cooldown
	_pick_radius = _pick_shape.shape.radius
	_vortex = _surface.material_override.duplicate()
	_surface.material_override = _vortex
	var copies := ComponentSetup.duplicate_materials($Model, [PORTAL_CRYSTAL, PORTAL_CORE])
	_crystal = copies[PORTAL_CRYSTAL] as StandardMaterial3D
	_core = copies[PORTAL_CORE] as StandardMaterial3D
	_sync_visuals()
	_publish_state(true)

func set_open(value: bool) -> void:
	requested_open = value
	if not value: pulse = 0.0
	_sync_visuals()
	_publish_state()

func is_open() -> bool:
	return requested_open and grid_powered and aperture >= 1.0

func is_power_requested() -> bool:
	return requested_open

func _on_grid_power_changed(_available: bool) -> void:
	if not grid_powered:
		pulse = 0.0
	_sync_visuals()
	_publish_state()

func emit_resonance() -> void:
	if not is_open() or pulse > 0.0: return
	pulse = 1.0
	_sync_visuals()
	resonance_emitted.emit()
	_publish_state()

func status_text() -> String:
	if requested_open and not grid_powered: return "NO GRID POWER • GATE DORMANT"
	if is_open():
		if _summon_timer > 0.0:
			return "GATE OPEN • NEXT SUMMONS %.0f s" % _summon_timer
		if active_allies() >= max_active_allies:
			return "GATE OPEN • SQUAD AT CAPACITY"
		return "GATE OPEN • REINFORCEMENTS READY"
	if requested_open: return "OPENING • STABILIZING VORTEX"
	if aperture > 0.0: return "CLOSING • DISSIPATING ENERGY"
	return "GATE DORMANT"

func summon_ready() -> bool:
	if not is_open() or _summon_timer > 0.0:
		return false
	var plan := _summon_plan()
	if int(plan.count) <= 0:
		return false
	var economy := _economy()
	if economy == null:
		return true
	return bool(economy.call("can_afford", float(plan.cost)))

## The next summon's actual squad size and proportional cost. The gate only
## charges for constructs that fit in the remaining ally allowance.
func summon_plan() -> Dictionary:
	return _summon_plan()

func _summon_plan() -> Dictionary:
	_prune_allies()
	var room := maxi(0, max_active_allies - _allies.size())
	var count := clampi(squad_size, 0, room)
	if selected_unit == "votive_twins":
		count -= count % 2
	if count <= 0:
		return {"count": 0, "cost": 0.0}
	var cost := summon_cost * float(count) / float(maxi(1, squad_size))
	var positions: Array[Vector3] = []
	var navigation := get_tree().get_first_node_in_group("battlefield_navigation") if is_inside_tree() else null
	if selected_unit != "construct" and navigation != null:
		if not navigation.is_initialized():
			return {"count": 0, "cost": 0.0}
		for index in count:
			var found := false
			for attempt in 96:
				var angle := TAU * float(attempt % 24) / 24.0
				var point := global_position + Vector3(cos(angle), 0, sin(angle)) * (4.0 + float(attempt / 24) * 2.0)
				if not navigation.is_walkable_at(point):
					continue
				var crowded := false
				for previous in positions:
					if previous.distance_to(point) < 2.0:
						crowded = true
				if crowded:
					continue
				point.y = navigation.height_at(point)
				positions.append(point)
				found = true
				break
			if not found:
				return {"count": 0, "cost": 0.0}
	return {"count": count, "cost": cost, "positions": positions}

func effective_summon_cooldown() -> float:
	if not is_inside_tree():
		return summon_cooldown
	return summon_cooldown * SupportNetwork.cooldown_scale(get_tree(), global_position)

func summon_time_remaining() -> float:
	return _summon_timer

func active_allies() -> int:
	_prune_allies()
	return _allies.size()

## Calls a squad of allied constructs through the open gate. Returns how many
## arrived; spends materials only when a squad is actually summoned.
func summon_reinforcements() -> int:
	if not is_open() or _summon_timer > 0.0:
		return 0
	var plan := _summon_plan()
	var count := int(plan.count)
	if count <= 0:
		return 0
	var economy := _economy()
	if economy != null and not bool(economy.call("spend", float(plan.cost))):
		return 0
	var first := _allies.size()
	for index in count:
		_spawn_reinforcement(index, plan.positions[index] if not plan.positions.is_empty() else null)
	if selected_unit == "votive_twins":
		for index in range(first, _allies.size(), 2):
			_allies[index].pair_with(_allies[index + 1])
	_summon_timer = summon_cooldown
	pulse = 1.0
	_sync_visuals()
	reinforcements_summoned.emit(count)
	_publish_state(true)
	return count

func _spawn_reinforcement(index: int, spawn_position: Variant = null) -> void:
	var blueprint := selected_blueprint()
	var scene: PackedScene = blueprint.scene
	var ally := scene.instantiate() as Node3D if scene != null else ReinforcementScript.new() as Node3D
	ally.remove_from_group("enemies")
	ally.remove_from_group("enemy_models")
	ally.set("faction", &"ally")
	if scene != null:
		ally.set("engagement_range", 140.0)
	ally.name = "%sReinforcement%02d" % [name, _allies.size() + 1]
	var offset := Vector3(
		cos(float(index) * TAU / float(maxi(1, squad_size))) * 1.1,
		0.9,
		1.4)
	get_parent().add_child(ally)
	ally.global_position = to_global(offset) if spawn_position == null else spawn_position
	if scene == null:
		ally.set("home_position", ally.global_position)
	else:
		var navigation := get_tree().get_first_node_in_group("battlefield_navigation")
		if navigation != null and navigation.is_initialized():
			ally.global_position.y = navigation.height_at(ally.global_position)
	_allies.append(ally)
	ally.tree_exiting.connect(_on_ally_exiting.bind(ally), CONNECT_ONE_SHOT)

func _on_ally_exiting(ally: Node3D) -> void:
	_allies.erase(ally)

func _prune_allies() -> void:
	for index in range(_allies.size() - 1, -1, -1):
		var ally := _allies[index]
		if ally == null or not is_instance_valid(ally) or ally.is_queued_for_deletion() or not ally.is_inside_tree() or (ally.has_method("is_alive") and not ally.is_alive()):
			_allies.remove_at(index)

func _economy() -> Node:
	if not is_inside_tree():
		return null
	var node := get_tree().get_first_node_in_group(ECONOMY_GROUP)
	return node if node != null and is_instance_valid(node) else null

func _director_in_combat() -> bool:
	if not is_inside_tree():
		return false
	var director := get_tree().get_first_node_in_group(DIRECTOR_GROUP)
	if director == null or not is_instance_valid(director):
		return false
	return StringName(director.call("get_phase")) == &"combat"

func _tick_summon(delta: float) -> void:
	if _summon_timer > 0.0:
		var scale := 1.0
		if is_inside_tree():
			scale = maxf(0.05, SupportNetwork.cooldown_scale(get_tree(), global_position))
		_summon_timer = maxf(0.0, _summon_timer - delta / scale)
	if auto_summon and is_open() and summon_ready() and _director_in_combat():
		summon_reinforcements()

func _process(delta: float) -> void:
	var target := 1.0 if requested_open and grid_powered else 0.0
	_tick_summon(delta)
	if aperture != target or pulse > 0.0:
		var previous := aperture
		aperture = move_toward(aperture, target, delta / maxf(activation_time, .1))
		pulse = maxf(0.0, pulse - delta / ComponentStyle.PORTAL_PULSE_DECAY)
		_sync_visuals()
		if aperture != previous and aperture == target:
			if target >= 1.0: gate_opened.emit()
			else: gate_closed.emit()
	_publish_state()

func _publish_state(force := false) -> void:
	var snapshot := {
		"status": status_text(),
		"unit": selected_unit,
		"aperture": roundi(aperture * 100.0),
		"requested_open": requested_open,
		"open": is_open(),
		"pulsing": pulse > 0.0,
		"cooldown": roundi(_summon_timer),
		"allies": active_allies(),
		"ready": summon_ready(),
	}
	if force or snapshot != _last_state:
		_last_state = snapshot
		state_changed.emit()

func _sync_visuals() -> void:
	if _vortex == null: return
	_surface.visible = aperture > ComponentStyle.PORTAL_APERTURE_EPSILON
	# Match the visible disk; a dormant gate leaves the opening selectable through.
	_pick_shape.disabled = aperture <= ComponentStyle.PORTAL_APERTURE_EPSILON
	_pick_shape.shape.radius = maxf(ComponentStyle.PORTAL_APERTURE_EPSILON, _pick_radius * aperture)
	_vortex.set_shader_parameter("aperture", aperture)
	_vortex.set_shader_parameter("pulse", pulse)
	_light.light_energy = aperture * (ComponentStyle.PORTAL_LIGHT_BASE + pulse * ComponentStyle.PORTAL_LIGHT_PULSE)
	_crystal.emission_enabled = aperture > 0.0
	_crystal.emission_energy_multiplier = aperture * (ComponentStyle.PORTAL_CRYSTAL_EMISSION_BASE + pulse * ComponentStyle.PORTAL_CRYSTAL_EMISSION_PULSE)
	_crystal.albedo_color = ComponentStyle.PORTAL_CRYSTAL_COLOR * (ComponentStyle.PORTAL_CRYSTAL_MIN + ComponentStyle.PORTAL_CRYSTAL_RANGE * aperture)
	_core.albedo_color = ComponentStyle.PORTAL_CORE_COLOR * (ComponentStyle.PORTAL_CORE_MIN + ComponentStyle.PORTAL_CORE_RANGE * aperture)
	_core.emission_enabled = aperture > 0.0


func selected_blueprint() -> Dictionary:
	for blueprint in SUMMON_UNITS:
		if blueprint.id == selected_unit:
			return blueprint
	return SUMMON_UNITS[0]

func select_unit(id: String) -> void:
	for blueprint in SUMMON_UNITS:
		if blueprint.id == id:
			selected_unit = id
			_publish_state(true)
			return
