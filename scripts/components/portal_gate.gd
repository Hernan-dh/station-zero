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
var SUMMON_UNITS: Array[Dictionary] = preload("res://scripts/summon_catalog.gd").units()

@export var selected_unit := "construct"
@export var auto_unit := "construct"

const ECONOMY_GROUP := &"economy"
const DIRECTOR_GROUP := &"wave_director"

@export var starts_open := true
@export_range(.1, 20.0) var activation_time := 2.4
@export var squad_size := 2
@export var max_active_allies := 6
@export var auto_summon := true

var rally_point := Vector3.ZERO
var rally_configured := false
var setting_rally := false
@export var defense_radius := 18.0
var _selection_display := false
var _rally_marker: MeshInstance3D
var _rally_preview: MeshInstance3D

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
	add_to_group("portal_gates")
	rally_point = global_position
	requested_open = starts_open
	aperture = 1.0 if starts_open else 0.0
	_summon_timer = float(selected_blueprint().cooldown)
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
	return summon_status()

func summon_status(unit_id := "") -> String:
	if not is_alive(): return "GATE DESTROYED"
	if requested_open and not grid_powered: return "NO GRID POWER"
	if not requested_open: return "GATE CLOSED"
	if not is_open(): return "GATE OPENING"
	var plan := _summon_plan(unit_id)
	if not str(plan.get("reason", "")).is_empty():
		return plan.reason
	var economy := _economy()
	if economy != null and not bool(economy.can_afford(float(plan.cost))):
		return "INSUFFICIENT MATERIALS • NEED %d" % ceili(plan.cost)
	if _summon_timer > 0:
		return "RECHARGING • %.1f s LEFT" % summon_time_remaining()
	return "READY • %d UNITS / %d MATERIALS" % [plan.count, ceili(plan.cost)]

func summon_ready(unit_id := "") -> bool:
	return summon_status(unit_id).begins_with("READY")

## The next summon's actual squad size and proportional cost. The gate only
## charges for constructs that fit in the remaining ally allowance.
func summon_plan() -> Dictionary:
	return _summon_plan()

func _summon_plan(unit_id := "") -> Dictionary:
	var blueprint := blueprint_for(unit_id if not unit_id.is_empty() else selected_unit)
	var chosen: String = blueprint.id
	_prune_allies()
	var room := maxi(0, max_active_allies - _allies.size())
	var count := clampi(squad_size, 0, room)
	if chosen == "votive_twins":
		count -= count % 2
	if count <= 0:
		return {"count": 0, "cost": 0.0, "reason": "PAIR NEEDS 2 FREE SLOTS" if chosen == "votive_twins" and room > 0 else "SQUAD AT CAPACITY"}
	var cost := float(blueprint.cost) * count
	var positions: Array[Vector3] = []
	var navigation := get_tree().get_first_node_in_group("battlefield_navigation") if is_inside_tree() else null
	if chosen != "construct" and navigation != null:
		if not navigation.is_initialized():
			return {"count": 0, "cost": cost, "reason": "WAITING FOR NAVIGATION"}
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
				return {"count": 0, "cost": cost, "reason": "DEPLOYMENT AREA BLOCKED"}
	return {"count": count, "cost": cost, "positions": positions}

func effective_summon_cooldown() -> float:
	if not is_inside_tree():
		return float(selected_blueprint().cooldown)
	return float(selected_blueprint().cooldown) * SupportNetwork.cooldown_scale(get_tree(), global_position)

func summon_time_remaining() -> float:
	var scale := SupportNetwork.cooldown_scale(get_tree(), global_position) if is_inside_tree() else 1.0
	return _summon_timer * maxf(0.05, scale)

func active_allies() -> int:
	_prune_allies()
	return _allies.size()

## Calls a squad of allied constructs through the open gate. Returns how many
## arrived; spends materials only when a squad is actually summoned.
func summon_reinforcements(unit_id := "") -> int:
	var chosen: String = blueprint_for(unit_id if not unit_id.is_empty() else selected_unit).id
	if not is_open() or _summon_timer > 0.0:
		return 0
	var plan := _summon_plan(chosen)
	var count := int(plan.count)
	if count <= 0:
		return 0
	var economy := _economy()
	if economy != null and not bool(economy.call("spend", float(plan.cost))):
		return 0
	var first := _allies.size()
	for index in count:
		_spawn_reinforcement(index, plan.positions[index] if not plan.positions.is_empty() else null, chosen)
	if chosen == "votive_twins":
		for index in range(first, _allies.size(), 2):
			_allies[index].pair_with(_allies[index + 1])
	_summon_timer = float(blueprint_for(chosen).cooldown)
	pulse = 1.0
	_sync_visuals()
	reinforcements_summoned.emit(count)
	_publish_state(true)
	return count

func _spawn_reinforcement(index: int, spawn_position: Variant = null, unit_id := "") -> void:
	var blueprint := blueprint_for(unit_id if not unit_id.is_empty() else selected_unit)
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
	ally.defend_radius = defense_radius
	ally.set_rally_point(rally_point)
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
	if auto_summon and is_open() and summon_ready(auto_unit) and _director_in_combat():
		summon_reinforcements(auto_unit)

func _process(delta: float) -> void:
	_update_rally_display()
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
		"auto_unit": auto_unit,
		"rally": rally_point,
		"setting_rally": setting_rally,
		"summon_cooldown": effective_summon_cooldown(),
		"aperture": roundi(aperture * 100.0),
		"requested_open": requested_open,
		"open": is_open(),
		"pulsing": pulse > 0.0,
		"cooldown": snappedf(summon_time_remaining(), 0.1),
		"auto_status": summon_status(auto_unit),
		"plan": Vector2(summon_plan().count, summon_plan().cost),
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
	return blueprint_for(selected_unit)

func blueprint_for(id: String) -> Dictionary:
	for blueprint in SUMMON_UNITS:
		if blueprint.id == id:
			return blueprint
	return SUMMON_UNITS[0]

func select_unit(id: String) -> void:
	for blueprint in SUMMON_UNITS:
		if blueprint.id == id:
			selected_unit = id
			_publish_state(true)
			return

func select_auto_unit(id: String) -> void:
	for blueprint in SUMMON_UNITS:
		if blueprint.id == id:
			auto_unit = id
			_publish_state(true)
			return

func begin_rally_selection() -> void:
	for gate in get_tree().get_nodes_in_group("portal_gates"):
		gate.setting_rally = false
	setting_rally = true
	_publish_state(true)

func set_rally_point(point: Vector3) -> bool:
	var navigation := get_tree().get_first_node_in_group("battlefield_navigation")
	if navigation == null or not navigation.is_initialized() or not navigation.is_walkable_at(point):
		return false
	point.y = navigation.height_at(point)
	if not is_finite(point.y):
		return false
	if is_instance_valid(_rally_preview):
		_rally_preview.hide()
	rally_point = point
	rally_configured = true
	setting_rally = false
	for ally in _allies:
		if is_instance_valid(ally) and ally.is_alive():
			ally.set_rally_point(point)
	_refresh_rally_marker()
	_publish_state(true)
	return true

func _input(event: InputEvent) -> void:
	if not setting_rally or not is_alive():
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed):
		setting_rally = false
		_publish_state(true)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if get_viewport().gui_get_hovered_control() != null:
			return
		get_viewport().set_input_as_handled()
		if event.pressed:
			var camera := get_viewport().get_camera_3d()
			if camera == null:
				return
			var placement := preload("res://scripts/build_placement.gd").new(self)
			var hit := placement.raycast_terrain(camera, event.position)
			if not hit.is_empty():
				set_rally_point(hit.position)

func set_selection_display(selected: bool) -> void:
	_selection_display = selected
	if not selected:
		setting_rally = false
	_update_rally_display()

func _overlay() -> MeshInstance3D:
	var overlay := preload("res://scripts/components/rally_overlay.gd").new()
	add_child(overlay)
	overlay.hide()
	return overlay

func _refresh_rally_marker() -> void:
	var navigation := get_tree().get_first_node_in_group("battlefield_navigation")
	if not _selection_display or not is_alive() or navigation == null or not navigation.is_initialized():
		if is_instance_valid(_rally_marker):
			_rally_marker.hide()
		return
	if not is_instance_valid(_rally_marker):
		_rally_marker = _overlay()
	_rally_marker.show_at(rally_point, defense_radius, navigation)

func preview_rally_point(point: Vector3) -> bool:
	var navigation := get_tree().get_first_node_in_group("battlefield_navigation")
	if navigation == null or not navigation.is_initialized():
		return false
	if not is_instance_valid(_rally_preview):
		_rally_preview = _overlay()
	var valid: bool = navigation.is_walkable_at(point) and is_finite(float(navigation.height_at(point)))
	_rally_preview.show_at(point, defense_radius, navigation, valid, true)
	return valid

func _update_rally_display() -> void:
	if is_instance_valid(_rally_preview):
		_rally_preview.hide()
	if not _selection_display or not is_alive():
		if is_instance_valid(_rally_marker):
			_rally_marker.hide()
		return
	if not is_instance_valid(_rally_marker) or not _rally_marker.visible:
		_refresh_rally_marker()
	if not setting_rally or get_viewport().gui_get_hovered_control() != null:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var placement := preload("res://scripts/build_placement.gd").new(self)
	var hit := placement.raycast_terrain(camera, get_viewport().get_mouse_position())
	if not hit.is_empty():
		preview_rally_point(hit.position)
