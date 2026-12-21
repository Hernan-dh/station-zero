extends Node3D

signal health_changed(current: float, maximum: float)
signal damaged(amount: float, current: float, source: Node)
signal defeated
signal death_started(source: Node)
signal attack_started(target: Node3D)
signal attacked(target: Node3D, amount: float)
signal ability_used(ability_id: StringName, target: Node3D)
signal status_effect_applied(effect: Resource, source: Node)
signal status_effect_removed(effect: Resource)
signal animation_state_changed(state: StringName)

const Faction = preload("res://scripts/components/combat_faction.gd")
const Targeting = preload("res://scripts/components/combat_targeting.gd")
const AnimationScript = preload("res://scripts/components/unit_animation.gd")

const COMBAT_UNIT_GROUP := &"combat_units"
const UNIT_GROUP := &"units"
const ENEMY_GROUP := &"enemies"
const ALLY_GROUP := &"allies"
const PLAYER_GROUP := &"player_units"
const ATTACK_COOLDOWN := &"attack"

@export_multiline var ability_description := "Uses its basic attack against hostile targets."
@export var faction: StringName = Faction.ENEMY
@export var max_health := 100.0
@export var health := 100.0
@export_range(0.0, 30.0) var travel_speed := 2.5
@export var flying := false
@export var aim_height := 1.0
@export_range(0.0, 10000.0) var attack_damage := 6.0
@export_range(0.1, 60.0) var attack_range := 3.0
@export_range(0.1, 30.0) var attack_interval := 1.5
@export_range(0.0, 1.0) var attack_impact_fraction := 0.38
@export var auto_engage := false
@export_range(0.0, 40.0) var engagement_range := 0.0
@export var requires_line_of_sight := false
@export_range(0.0, 10.0) var death_hold_time := 0.0
@export var abilities: Array[Resource] = []:
	set(value):
		abilities.clear()
		for item in value:
			if item is Resource:
				abilities.append(item)
		if is_node_ready():
			_prepare_abilities()

var portrait_mode := false
var has_rally_point := false
var rally_point := Vector3.ZERO
@export var defend_radius := 18.0

var _defeated := false
var _registered := false
var _navigator: Node
var _animation: Node
var _cooldowns: Dictionary = {}
var _status_effects: Dictionary = {}
var _ability_keys: Array[StringName] = []
var _pending_attacks: Array[Dictionary] = []
var _combat_target: Node3D
var _direct_moving := false
var _direct_attacking := false
var _death_timer := 0.0
var _last_damage_source: Node

func _ready() -> void:
	if portrait_mode:
		return
	_ensure_health()
	_register()
	_setup_animation()
	_bind_navigator()
	_prepare_abilities()
	_sync_animation()
	if travel_speed > 0.0 and not has_node("MovementHistory"):
		var history := preload("res://scripts/components/movement_history.gd").new()
		history.name = "MovementHistory"
		add_child(history)

func _physics_process(delta: float) -> void:
	if _defeated:
		if _death_timer > 0.0:
			_death_timer = maxf(0.0, _death_timer - delta)
			if _death_timer <= 0.0:
				_finish_death()
		return
	_tick_status_effects(delta)
	if _defeated:
		return
	_tick_cooldowns(delta)
	_update_combat()
	_sync_animation()

func _ensure_health() -> void:
	max_health = maxf(max_health, 1.0)
	health = clampf(health, 0.0, max_health)

func _register() -> void:
	if _registered:
		return
	_registered = true
	_add_faction_groups(faction)

func _add_faction_groups(value: StringName) -> void:
	add_to_group(COMBAT_UNIT_GROUP)
	add_to_group(UNIT_GROUP)
	add_to_group(StringName("faction_%s" % String(value)))
	if value == Faction.ENEMY:
		add_to_group(ENEMY_GROUP)
	elif value == Faction.ALLY:
		add_to_group(ALLY_GROUP)
	elif value == Faction.PLAYER:
		add_to_group(PLAYER_GROUP)

func _remove_faction_groups(value: StringName) -> void:
	remove_from_group(COMBAT_UNIT_GROUP)
	remove_from_group(UNIT_GROUP)
	remove_from_group(ENEMY_GROUP)
	remove_from_group(ALLY_GROUP)
	remove_from_group(PLAYER_GROUP)
	remove_from_group(StringName("faction_%s" % String(value)))

func _remove_registration() -> void:
	_remove_faction_groups(faction)
	_registered = false

func _setup_animation() -> void:
	_animation = get_node_or_null("UnitAnimation")
	if _animation == null:
		_animation = AnimationScript.new()
		_animation.name = "UnitAnimation"
		add_child(_animation)
	_animation.state_changed.connect(_on_animation_state_changed)
	_animation.attack_impact.connect(_on_attack_impact)
	_animation.death_finished.connect(_on_death_animation_finished)
	_animation.call("setup", self, _animation_clip_aliases())

func _bind_navigator() -> void:
	_navigator = get_node_or_null("Navigator")
	if _navigator != null and _navigator.has_signal("state_changed"):
		_navigator.state_changed.connect(_on_navigation_state_changed)

func _prepare_abilities() -> void:
	_ability_keys.clear()
	for index in abilities.size():
		var ability := abilities[index]
		var id := StringName("ability_%d" % index)
		if ability != null:
			var configured := StringName(ability.get("id"))
			if configured != &"":
				id = configured
		_ability_keys.append(id)
		if not _cooldowns.has(id):
			_cooldowns[id] = 0.0

func _animation_clip_aliases() -> Dictionary:
	return {}

func _on_unit_death() -> void:
	pass

func take_damage(amount: float, source: Node = null) -> float:
	if _defeated or not is_finite(amount) or amount <= 0.0:
		return 0.0
	var applied := amount * _damage_taken_multiplier()
	if applied <= 0.0:
		damaged.emit(0.0, health, source)
		return 0.0
	health = maxf(0.0, health - applied)
	health_changed.emit(health, max_health)
	damaged.emit(applied, health, source)
	if health <= 0.0:
		die(source)
	return applied

func heal(amount: float) -> float:
	if _defeated or not is_finite(amount) or amount <= 0.0:
		return 0.0
	var before := health
	health = minf(max_health, health + amount)
	var restored := health - before
	if restored > 0.0:
		health_changed.emit(health, max_health)
	return restored

func die(source: Node = null) -> void:
	if _defeated:
		return
	_defeated = true
	_last_damage_source = source
	_cancel_pending_attacks()
	_combat_target = null
	_direct_moving = false
	_direct_attacking = false
	if _navigator != null and _navigator.has_method("stop"):
		_navigator.call("stop")
	_remove_registration()
	_clear_status_effects()
	_on_unit_death()
	death_started.emit(source)
	defeated.emit()
	var animated := false
	if _animation != null:
		animated = bool(_animation.call("play_death"))
	if animated:
		_death_timer = maxf(death_hold_time, 10.0)
		return
	if death_hold_time > 0.0:
		_death_timer = death_hold_time
		return
	_finish_death()

func _finish_death() -> void:
	if is_queued_for_deletion():
		return
	queue_free()

func get_health() -> float:
	return health

func get_max_health() -> float:
	return max_health

func health_fraction() -> float:
	return clampf(health / maxf(max_health, 0.001), 0.0, 1.0)

func is_alive() -> bool:
	return not _defeated and health > 0.0

func is_defeated() -> bool:
	return _defeated

func get_faction() -> StringName:
	return faction

func set_faction(value: StringName) -> void:
	var previous := faction
	var next := Faction.normalize(value)
	if previous == next:
		return
	if _registered:
		_remove_faction_groups(previous)
	faction = next
	if _registered:
		_add_faction_groups(faction)

func is_hostile_to(other: Node) -> bool:
	return Targeting.is_hostile(self, other)

func get_aim_position() -> Vector3:
	return to_global(Vector3(0.0, aim_height, 0.0))

func add_status_effect(effect: Resource, source: Node = null) -> Resource:
	if _defeated or effect == null:
		return null
	var id := StringName(effect.get("id"))
	if id == &"":
		id = StringName("status_%d" % effect.get_instance_id())
	if _status_effects.has(id):
		var existing := _status_effects[id] as Resource
		existing.call("refresh", source, true)
		if bool(existing.get("stun")):
			_cancel_pending_attacks()
		status_effect_applied.emit(existing, source)
		return existing
	var instance := effect.call("copy_for", source) as Resource
	if instance == null:
		return null
	instance.set("id", id)
	_status_effects[id] = instance
	if is_stunned():
		_cancel_pending_attacks()
	status_effect_applied.emit(instance, source)
	return instance

func remove_status_effect(id_or_effect: Variant) -> void:
	var id := _status_id(id_or_effect)
	if id != &"":
		_remove_status(id)

func _remove_status(id: StringName) -> void:
	if not _status_effects.has(id):
		return
	var effect := _status_effects[id] as Resource
	_status_effects.erase(id)
	status_effect_removed.emit(effect)

func clear_status_effects() -> void:
	for key in _status_effects.keys():
		_remove_status(key)

func _clear_status_effects() -> void:
	if _status_effects.is_empty():
		return
	for key in _status_effects.keys():
		var effect := _status_effects[key] as Resource
		status_effect_removed.emit(effect)
	_status_effects.clear()

func has_status_effect(id_or_effect: Variant) -> bool:
	var id := _status_id(id_or_effect)
	if id == &"borrowed_shade":
		return Targeting.covered_by_shadow(self)
	return id != &"" and _status_effects.has(id)

func get_status_effect(id: StringName) -> Resource:
	return _status_effects.get(id) as Resource

func get_status_effects() -> Array[Resource]:
	var result: Array[Resource] = []
	for effect in _status_effects.values():
		result.append(effect)
	return result

func _status_id(value: Variant) -> StringName:
	if value is StringName:
		return value
	if value is String:
		return StringName(value)
	if value is Resource:
		return StringName(value.get("id"))
	return &""

func _tick_status_effects(delta: float) -> void:
	if _status_effects.is_empty():
		return
	var expired: Array[StringName] = []
	for id in _status_effects.keys():
		var effect := _status_effects[id] as Resource
		var damage := float(effect.call("advance", delta))
		if damage > 0.0:
			take_damage(damage, effect.get("source") as Node)
		if _defeated:
			return
		if bool(effect.call("is_expired")):
			expired.append(id)
	for id in expired:
		_remove_status(id)
	if is_stunned() and (not _pending_attacks.is_empty() or _attack_animation_active()):
		_cancel_pending_attacks()

func _status_modifier(property: StringName) -> float:
	var result := 1.0
	for effect in _status_effects.values():
		result *= float((effect as Resource).call("modifier", property))
	return result

func _damage_taken_multiplier() -> float:
	return _status_modifier(&"damage_taken_multiplier")

func _damage_dealt_multiplier() -> float:
	return _status_modifier(&"damage_dealt_multiplier")

func is_stunned() -> bool:
	for effect in _status_effects.values():
		if bool((effect as Resource).get("stun")):
			return true
	return false

func get_effective_move_speed() -> float:
	if _defeated or is_stunned():
		return 0.0
	return maxf(0.0, travel_speed) * _status_modifier(&"move_speed_multiplier")

func get_effective_cooldown_rate() -> float:
	return _status_modifier(&"cooldown_rate_multiplier")

func get_effective_attack_damage() -> float:
	return maxf(0.0, attack_damage) * _damage_dealt_multiplier()

func start_cooldown(id: StringName, seconds: float) -> void:
	_cooldowns[id] = maxf(0.0, seconds)

func get_cooldown(id: StringName) -> float:
	return float(_cooldowns.get(id, 0.0))

func is_ready(id: StringName) -> bool:
	return get_cooldown(id) <= 0.0

func _tick_cooldowns(delta: float) -> void:
	if _cooldowns.is_empty():
		return
	var rate := get_effective_cooldown_rate()
	for key in _cooldowns.keys():
		var remaining := float(_cooldowns[key])
		if remaining <= 0.0:
			continue
		_cooldowns[key] = maxf(0.0, remaining - delta * rate)

func get_attack_cooldown() -> float:
	return get_cooldown(ATTACK_COOLDOWN)

func is_attack_busy() -> bool:
	return not _pending_attacks.is_empty() or _attack_animation_active()

func is_attack_ready() -> bool:
	return is_ready(ATTACK_COOLDOWN) and not is_stunned() and not is_attack_busy()

## Starts one basic attack if the target is alive, hostile, inside range and
## visible. The cooldown belongs to the unit, so navigation, abilities and
## direct callers all share the same attack cadence.
func try_attack(target: Node3D, damage_override := -1.0) -> bool:
	if not _can_attack_target(target):
		return false
	if not is_attack_ready():
		return false
	var damage := attack_damage if damage_override < 0.0 else damage_override
	start_cooldown(ATTACK_COOLDOWN, attack_interval)
	perform_basic_attack(target, damage)
	return true

func perform_basic_attack(target: Node3D, damage: float) -> void:
	if _defeated or is_stunned() or not is_instance_valid(target):
		return
	if not Targeting.is_hostile(self, target) or not Targeting.is_alive(target):
		return
	if not target.has_method("take_damage"):
		return
	attack_started.emit(target)
	var animated := false
	if _animation != null:
		animated = bool(_animation.call("play_attack", attack_impact_fraction))
	if animated:
		_pending_attacks.append({"target": target, "damage": damage})
	else:
		deal_damage_to(target, damage)

func deal_damage_to(target: Node3D, amount: float) -> float:
	if not is_instance_valid(target) or amount <= 0.0:
		return 0.0
	if not target.has_method("take_damage"):
		return 0.0
	if not Targeting.is_hostile(self, target):
		return 0.0
	var applied := amount * _damage_dealt_multiplier()
	var dealt := Targeting.apply_damage(target, applied, self)
	if dealt > 0.0:
		attacked.emit(target, applied)
	return dealt

func _on_attack_impact() -> void:
	if _pending_attacks.is_empty():
		return
	if _defeated or is_stunned():
		_cancel_pending_attacks()
		return
	var pending := _pending_attacks.duplicate()
	_pending_attacks.clear()
	for entry in pending:
		var stored: Variant = entry.get("target")
		if not is_instance_valid(stored) or not stored is Node3D:
			continue
		var target := stored as Node3D
		if not target.is_inside_tree():
			continue
		if not Targeting.is_alive(target) or not Targeting.is_hostile(self, target):
			continue
		if not _target_in_attack_range(target):
			continue
		if requires_line_of_sight and not Targeting.has_line_of_sight(self, target):
			continue
		deal_damage_to(target, float(entry.get("damage")))

func _can_attack_target(target: Node3D) -> bool:
	if _defeated or is_stunned() or not is_instance_valid(target):
		return false
	if not target.has_method("take_damage"):
		return false
	if not Targeting.is_alive(target) or not Targeting.is_hostile(self, target):
		return false
	if not _target_in_attack_range(target):
		return false
	if requires_line_of_sight and not Targeting.has_line_of_sight(self, target):
		return false
	return true

func _target_in_attack_range(target: Node3D) -> bool:
	return is_instance_valid(target) and Targeting.distance_between(self, target) <= attack_range + 0.05

func _attack_animation_active() -> bool:
	return _animation != null and _animation.has_method("is_attack_active") and bool(_animation.call("is_attack_active"))

func _cancel_pending_attacks() -> void:
	_pending_attacks.clear()
	if _animation != null and _animation.has_method("cancel_attack"):
		_animation.call("cancel_attack")

func _update_combat() -> void:
	if _defeated or not auto_engage:
		return
	var target := _select_combat_target()
	_combat_target = target
	if target == null:
		_clear_navigation_focus()
		return
	if _is_navigation_objective(target):
		_clear_navigation_focus()
	else:
		_set_navigation_focus(target)
	if not _target_in_attack_range(target):
		return
	if requires_line_of_sight and not Targeting.has_line_of_sight(self, target):
		return
	try_attack(target)

func _select_combat_target() -> Node3D:
	var unit_target: Node3D
	var best := _engagement_distance() * _engagement_distance()
	for candidate in Targeting.hostile_candidates(self):
		if has_rally_point and Vector2(candidate.global_position.x - rally_point.x, candidate.global_position.z - rally_point.z).length() > defend_radius:
			continue
		if candidate.has_method("has_status_effect") and candidate.has_status_effect(&"borrowed_shade"):
			continue
		if _navigator != null and _navigator.has_method("can_pursue") and not _navigator.can_pursue(candidate):
			continue
		var distance := get_aim_position().distance_squared_to(Targeting.aim_point(candidate))
		if distance <= best:
			best = distance
			unit_target = candidate
	if unit_target != null:
		return unit_target
	if _navigator == null or not _navigator.has_method("get_objective_target"):
		return null
	var objective := _navigator.call("get_objective_target") as Node3D
	if objective == null or not is_instance_valid(objective):
		return null
	var damageable := Targeting.ensure_damageable(objective) as Node3D
	if damageable == null or not Targeting.is_hostile(self, damageable):
		return null
	if not Targeting.is_alive(damageable):
		return null
	return damageable

func _engagement_distance() -> float:
	return maxf(attack_range, engagement_range)

func _is_navigation_objective(target: Node3D) -> bool:
	if _navigator == null or not _navigator.has_method("get_objective_target"):
		return false
	var objective := _navigator.call("get_objective_target") as Node3D
	if objective == null:
		return false
	return objective == target or target.get_parent() == objective

func _set_navigation_focus(target: Node3D) -> void:
	if _navigator == null or not _navigator.has_method("set_focus_target"):
		return
	_navigator.call("set_focus_target", target)

func _clear_navigation_focus() -> void:
	if _navigator == null or not _navigator.has_method("clear_focus_target"):
		return
	_navigator.call("clear_focus_target")

func add_ability(ability: Resource) -> void:
	if ability == null:
		return
	abilities.append(ability)
	_prepare_abilities()

func remove_ability(reference: Variant) -> void:
	var index := _ability_index(reference)
	if index < 0:
		return
	var id := _ability_keys[index]
	abilities.remove_at(index)
	_cooldowns.erase(id)
	_prepare_abilities()

func get_abilities() -> Array[Resource]:
	var result: Array[Resource] = []
	result.assign(abilities)
	return result

func get_ability(reference: Variant) -> Resource:
	var index := _ability_index(reference)
	return abilities[index] if index >= 0 else null

func ability_ready(reference: Variant) -> bool:
	var index := _ability_index(reference)
	if index < 0:
		return false
	return is_ready(_ability_keys[index]) and not is_stunned()

func get_ability_cooldown(reference: Variant) -> float:
	var index := _ability_index(reference)
	if index < 0:
		return 0.0
	return get_cooldown(_ability_keys[index])

func use_ability(reference: Variant, target: Node3D = null) -> bool:
	if _defeated or is_stunned():
		return false
	var index := _ability_index(reference)
	if index < 0:
		return false
	var ability := abilities[index]
	if ability == null:
		return false
	var id := _ability_keys[index]
	if not is_ready(id):
		return false
	var max_range := float(ability.get("range"))
	var requires_target := bool(ability.get("requires_target"))
	if target == null or not is_instance_valid(target):
		if requires_target:
			target = Targeting.nearest_hostile(self, global_position, max_range)
			if target == null:
				return false
	elif max_range > 0.0 and Targeting.distance_between(self, target) > max_range + 0.05:
		return false
	start_cooldown(id, float(ability.get("cooldown")))
	ability.call("execute", self, target)
	ability_used.emit(id, target)
	return true

func _ability_index(reference: Variant) -> int:
	if reference is int:
		return reference if reference >= 0 and reference < abilities.size() else -1
	if reference is Resource:
		return abilities.find(reference)
	if reference is String or reference is StringName:
		return _ability_keys.find(StringName(reference))
	return -1

func is_moving() -> bool:
	if _navigator != null and _navigator.has_method("is_moving"):
		return bool(_navigator.call("is_moving"))
	return _direct_moving

func is_attacking() -> bool:
	if _navigator != null and _navigator.has_method("is_attacking"):
		return bool(_navigator.call("is_attacking"))
	return _direct_attacking

func is_traveling() -> bool:
	return is_moving()

func get_attack_target() -> Node3D:
	if _combat_target != null and is_instance_valid(_combat_target):
		return _combat_target
	if _navigator != null and _navigator.has_method("get_attack_target"):
		return _navigator.call("get_attack_target") as Node3D
	return null

func get_combat_target() -> Node3D:
	return _combat_target if _combat_target != null and is_instance_valid(_combat_target) else null

func get_attack_range() -> float:
	return maxf(0.0, attack_range)

func get_animation_state() -> StringName:
	if _animation == null:
		return &""
	return StringName(_animation.call("get_state"))

func get_animation_state_name() -> StringName:
	return get_animation_state()

func _sync_animation() -> void:
	if _defeated or _animation == null:
		return
	_animation.call("sync", is_moving(), is_attacking())

func _on_navigation_state_changed(_state: StringName) -> void:
	_sync_animation()

func _on_animation_state_changed(state: StringName) -> void:
	animation_state_changed.emit(state)

func _on_death_animation_finished() -> void:
	if _defeated:
		_finish_death()

## Called only after _ready has built procedural geometry in a preview world.
func prepare_portrait() -> void:
	pass

func set_rally_point(point: Vector3) -> void:
	has_rally_point = true
	rally_point = point
	_combat_target = null
	if is_instance_valid(_navigator):
		_navigator.clear_focus_target()
		_navigator.set("_path", PackedVector3Array())
		_navigator.set("_repath_timer", 0.0)
