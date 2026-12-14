extends Node
## Wave-based survival director.
##
## A preparation phase counts down between waves. When it ends the director
## spawns a progressively stronger composition at dynamic points around the
## battlefield perimeter, tracks those actors independently of their spawn
## points, and rewards the outpost when the last one falls. The Habitat is the
## fail condition; losing it ends the run and offers a restart through the HUD.

signal phase_changed(phase: StringName)
signal wave_started(wave: int, enemy_count: int)
signal wave_completed(wave: int, reward: int)
signal enemies_changed(remaining: int, total: int)
signal game_over(wave: int)
signal notice(message: String, is_error: bool)

const MireBruteScene = preload("res://scenes/mire_brute.tscn")
const StormMantisScene = preload("res://scenes/storm_mantis.tscn")
const SunlanceSentinelScene = preload("res://scenes/sunlance_sentinel.tscn")
const ShardSwarmScene = preload("res://scenes/shard_swarm.tscn")
const PhantomReaverScene = preload("res://scenes/phantom_reaver.tscn")
const Layout = preload("res://scripts/world_layout.gd")

const SporeCannoneerScene = preload("res://scenes/spore_cannoneer.tscn")
const GloamSkaterScene = preload("res://scenes/gloam_skater.tscn")
const BackspoolScene = preload("res://scenes/backspool.tscn")
const VotiveTwinScene = preload("res://scenes/votive_twin.tscn")
var _unpaired_twins: Dictionary = {}
const LacquerAspScene = preload("res://scenes/lacquer_asp.tscn")
const KIND_ASP := &"asp"
const KIND_TWIN := &"twin"
const KIND_BACKSPOOL := &"backspool"
const KIND_SKATER := &"skater"
const KIND_CANNONEER := &"cannoneer"
const KIND_REAVER := &"reaver"
const KIND_SWARM := &"swarm"
const KIND_BRUTE := &"brute"
const KIND_MANTIS := &"mantis"
const KIND_SENTINEL := &"sentinel"

const DIRECTOR_GROUP := &"wave_director"
const ENEMY_GROUP := &"enemies"
const HABITAT_GROUP := &"habitat"
const NAV_GROUP := &"battlefield_navigation"
const LANE_GROUP := &"enemy_approaches"

const PHASE_PREPARATION := &"preparation"
const PHASE_COMBAT := &"combat"
const PHASE_GAME_OVER := &"game_over"

@export_range(0.0, 120.0) var first_preparation_time := 12.0
@export_range(0.0, 120.0) var preparation_time := 15.0
@export var base_wave_size := 4
@export_range(0.0, 8.0) var wave_size_growth := 1.4
@export var max_wave_size := 24
@export_range(10.0, 90.0) var spawn_radius := 66.0
@export_range(0.0, 1.0) var mantis_chance_start := 0.15
@export_range(0.0, 1.0) var mantis_chance_per_wave := 0.05
@export_range(0.0, 1.0) var mantis_chance_max := 0.6
@export_range(0.0, 1.0) var sentinel_chance_start := 0.08
@export_range(0.0, 1.0) var sentinel_chance_per_wave := 0.04
@export_range(0.0, 1.0) var sentinel_chance_max := 0.32
@export_range(1, 20) var sentinel_wave_start := 4
@export_range(1, 20) var swarm_wave_start := 3
@export var shard_swarm_speed := Vector2(4.0, 5.2)
@export_range(1, 20) var reaver_wave_start := 3
@export var phantom_reaver_speed := Vector2(4.2, 5.4)
@export var reward_base := 60
@export var reward_per_wave := 30
@export_range(0.0, 0.5) var health_growth := 0.14
@export_range(0.0, 0.5) var damage_growth := 0.1
@export_range(0.0, 0.2) var speed_growth := 0.025
@export var elite_interval := 5
@export_range(1.0, 4.0) var elite_health_multiplier := 1.8
@export_range(1.0, 4.0) var elite_damage_multiplier := 1.35
@export var mire_brute_speed := Vector2(2.1, 3.3)
@export var storm_mantis_speed := Vector2(3.2, 4.8)
@export var sunlance_sentinel_speed := Vector2(2.5, 3.6)

@export_range(1.0, 30.0) var reinforcement_delay := 6.0
var _pending_spawns: Array[Dictionary] = []
var _wave_elapsed := 0.0
var _spawn_plans: Dictionary = {}
var _warnings: Array[Node3D] = []
var _warning_wave := -1
var _warning_signature := ""
var _warning_clock := 0.0

var _wave := 0
var _phase: StringName = PHASE_PREPARATION
var _phase_timer := 0.0
var _wave_total := 0
var _active_enemies: Array[Node3D] = []
var _started := false
var _game_over := false
var _counter := 0

var _habitat: Node3D
var _economy: Node
var _navigation: Node
var _lanes: Array[Node3D] = []
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	add_to_group(DIRECTOR_GROUP)
	_rng.seed = hash(get_path())
	_collect_lanes()
	_bind_references()
	_wave = 0
	_phase = PHASE_PREPARATION
	_phase_timer = maxf(0.0, first_preparation_time)
	_started = true
	phase_changed.emit(_phase)

func _process(delta: float) -> void:
	if not _started or _game_over:
		return
	_sync_references()
	_update_spawn_warnings(delta)
	if _habitat_destroyed():
		_trigger_game_over()
		return
	if _phase == PHASE_PREPARATION:
		_phase_timer = maxf(0.0, _phase_timer - delta)
		if _phase_timer <= 0.0:
			_start_wave()
	elif _phase == PHASE_COMBAT:
		_wave_elapsed += delta
		_dispatch_spawns()
		_prune_active()
		if _active_enemies.is_empty() and _pending_spawns.is_empty():
			_complete_wave()

func _sync_references() -> void:
	if _navigation == null or not is_instance_valid(_navigation):
		_navigation = get_tree().get_first_node_in_group(NAV_GROUP)
		if _navigation == null and get_parent() != null:
			_navigation = get_parent().get_node_or_null("Navigation")
	if _economy == null or not is_instance_valid(_economy):
		_economy = _find_economy()
	if _habitat == null or not is_instance_valid(_habitat):
		_bind_habitat()

func _bind_references() -> void:
	_navigation = get_tree().get_first_node_in_group(NAV_GROUP)
	if _navigation == null and get_parent() != null:
		_navigation = get_parent().get_node_or_null("Navigation")
	_economy = _find_economy()
	_bind_habitat()

func _bind_habitat() -> void:
	_habitat = get_tree().get_first_node_in_group(HABITAT_GROUP) as Node3D
	if _habitat == null or not _habitat.has_signal("destroyed"):
		return
	var handler := Callable(self, "_on_habitat_destroyed")
	if not _habitat.is_connected("destroyed", handler):
		_habitat.connect("destroyed", handler)

func _find_economy() -> Node:
	var node := get_parent()
	while node != null:
		var economy := node.get_node_or_null("Economy")
		if economy != null:
			return economy
		node = node.get_parent()
	return get_tree().get_first_node_in_group("economy")

func _collect_lanes() -> void:
	_lanes.clear()
	for node in get_tree().get_nodes_in_group(LANE_GROUP):
		if node is Node3D and not _lanes.has(node):
			_lanes.append(node as Node3D)
	_lanes.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return str(a.name) < str(b.name))

func _habitat_destroyed() -> bool:
	if _habitat == null or not is_instance_valid(_habitat):
		return false
	if _habitat.has_method("is_destroyed") and _habitat.is_destroyed():
		return true
	return _habitat.has_method("get_health") and float(_habitat.get_health()) <= 0.0

func _start_wave() -> void:
	if not _navigation_ready():
		return
	var next_plan := get_spawn_plan(get_next_wave())
	for entry in next_plan:
		if entry["position"] == null:
			return
	_wave += 1
	_phase = PHASE_COMBAT
	_phase_timer = 0.0
	_wave_total = wave_enemy_count(_wave)
	phase_changed.emit(_phase)
	_spawn_wave(_wave, _wave_total)
	wave_started.emit(_wave, _wave_total)
	enemies_changed.emit(get_remaining_enemies(), _wave_total)
	var elite := _is_elite_wave(_wave)
	notice.emit(
		"WAVE %02d %s • %d HOSTILES INBOUND" % [_wave, ("ELITE " if elite else "") + wave_pattern(_wave), _wave_total],
		false)

func _complete_wave() -> void:
	var finished := _wave
	var reward := reward_for_wave(finished)
	if _economy != null and is_instance_valid(_economy) and _economy.has_method("add_materials"):
		_economy.add_materials(float(reward))
	_phase = PHASE_PREPARATION
	_phase_timer = maxf(0.0, preparation_time)
	wave_completed.emit(finished, reward)
	phase_changed.emit(_phase)
	enemies_changed.emit(0, 0)
	notice.emit("WAVE %02d CLEARED • +%d MATERIALS" % [finished, reward], false)

func _spawn_wave(wave: int, count: int) -> void:
	var health_multiplier := _health_multiplier(wave)
	var damage_multiplier := _damage_multiplier(wave)
	var speed_multiplier := _speed_multiplier(wave)
	var twin_count := 2 if wave >= 7 and count >= 2 else 0
	var asp_count := 1 if wave >= 3 and count - twin_count > 0 else 0
	var budget := count - twin_count - asp_count
	var sentinel_count := _sentinel_count(wave, budget)
	var swarm_count := _swarm_count(wave, budget - sentinel_count)
	var reaver_count := _reaver_count(wave, budget - sentinel_count - swarm_count)
	var backspool_count := 1 if wave >= 6 and budget - sentinel_count - swarm_count - reaver_count > 0 else 0
	var skater_count := _skater_count(wave, budget - sentinel_count - swarm_count - reaver_count - backspool_count)
	var cannoneer_count := _cannoneer_count(wave, budget - sentinel_count - swarm_count - reaver_count - skater_count - backspool_count)
	var mantis_count := _mantis_count(wave, budget - sentinel_count - swarm_count - reaver_count - cannoneer_count - skater_count - backspool_count)
	var plan := get_spawn_plan(wave)
	_pending_spawns.clear()
	_wave_elapsed = 0.0
	var pattern := wave_pattern(wave)
	for index in count:
		var fronts := 3 if pattern == "MULTI-FRONT" else 1
		var angle: float = plan[index]["angle"]

		var kind := KIND_BRUTE
		if index < sentinel_count:
			kind = KIND_SENTINEL
		elif index < sentinel_count + swarm_count:
			kind = KIND_SWARM
		elif index < sentinel_count + swarm_count + reaver_count:
			kind = KIND_REAVER
		elif index < sentinel_count + swarm_count + reaver_count + cannoneer_count:
			kind = KIND_CANNONEER
		elif index < sentinel_count + swarm_count + reaver_count + cannoneer_count + skater_count:
			kind = KIND_SKATER
		elif index < sentinel_count + swarm_count + reaver_count + cannoneer_count + skater_count + backspool_count:
			kind = KIND_BACKSPOOL
		elif index < sentinel_count + swarm_count + reaver_count + cannoneer_count + skater_count + backspool_count + mantis_count:
			kind = KIND_MANTIS
		if index >= budget and index < count - twin_count:
			kind = KIND_ASP
		if index >= count - twin_count:
			kind = KIND_TWIN
		var batch := mini(2, index * 3 / maxi(count, 1)) if pattern == "REINFORCEMENTS" else 0
		_pending_spawns.append({"time": float(batch) * reinforcement_delay,
			"angle": angle, "spawn": plan[index], "wave": wave, "kind": kind,
			"health": health_multiplier, "damage": damage_multiplier, "speed": speed_multiplier})
	_dispatch_spawns()

func wave_pattern(wave: int) -> String:
	return ["CONCENTRATED", "MULTI-FRONT", "REINFORCEMENTS"][posmod(wave - 1, 3)]

func _dispatch_spawns() -> void:
	if not _navigation_ready():
		return
	for i in range(_pending_spawns.size() - 1, -1, -1):
		var entry := _pending_spawns[i]
		if float(entry["time"]) > _wave_elapsed:
			continue
		_validate_spawn(entry["spawn"])
		if entry["spawn"]["position"] == null:
			continue
		_pending_spawns.remove_at(i)
		_spawn_enemy(entry["angle"], entry["wave"], entry["kind"], entry["health"], entry["damage"], entry["speed"], entry["spawn"]["position"])


func wave_enemy_count(wave: int) -> int:
	var grown := base_wave_size + int(round(float(maxi(wave, 1) - 1) * wave_size_growth))
	return clampi(grown, 1, max_wave_size)

func reward_for_wave(wave: int) -> int:
	var reward := reward_base + maxi(wave - 1, 0) * reward_per_wave
	if _is_elite_wave(wave):
		reward = int(round(float(reward) * 1.5))
	return reward

## Advance intel used by the Communications Array: composition and strength of
## an upcoming wave without spawning anything.
func get_wave_preview(wave: int) -> Dictionary:
	var count := wave_enemy_count(wave)
	var twins := 2 if wave >= 7 and count >= 2 else 0
	var asps := 1 if wave >= 3 and count - twins > 0 else 0
	var budget := count - twins - asps
	var sentinels := _sentinel_count(wave, budget)
	var swarms := _swarm_count(wave, budget - sentinels)
	var reavers := _reaver_count(wave, budget - sentinels - swarms)
	var backspools := 1 if wave >= 6 and budget - sentinels - swarms - reavers > 0 else 0
	var skaters := _skater_count(wave, budget - sentinels - swarms - reavers - backspools)
	var cannoneers := _cannoneer_count(wave, budget - sentinels - swarms - reavers - skaters - backspools)
	var mantises := _mantis_count(wave, budget - sentinels - swarms - reavers - cannoneers - skaters - backspools)
	return {
		"wave": wave,
		"count": count,
		"pattern": wave_pattern(wave),
		"directions": get_attack_directions(wave),
		"mantises": mantises,
		"sentinels": sentinels,
		"swarms": swarms,
		"reavers": reavers,
		"cannoneers": cannoneers,
		"skaters": skaters,
		"backspools": backspools,
		"twins": twins,
		"asps": asps,
		"brutes": maxi(0, budget - sentinels - swarms - reavers - cannoneers - skaters - backspools - mantises),
		"elite": _is_elite_wave(wave),
		"health_multiplier": _health_multiplier(wave),
		"damage_multiplier": _damage_multiplier(wave),
	}

## Previews the next `levels` waves, clamped to what the network can see.
func get_wave_previews(levels: int) -> Array[Dictionary]:
	var previews: Array[Dictionary] = []
	for offset in clampi(levels, 0, 3):
		previews.append(get_wave_preview(get_next_wave() + offset))
	return previews

func _is_elite_wave(wave: int) -> bool:
	return elite_interval > 0 and wave % elite_interval == 0

func _skater_count(wave: int, count: int) -> int:
	return 1 if wave >= 5 and count > 0 else 0

func _cannoneer_count(wave: int, count: int) -> int:
	return clampi(roundi(count * 0.2), 1, count) if wave >= 4 and count > 0 else 0

func _reaver_count(wave: int, count: int) -> int:
	if wave < reaver_wave_start or count <= 0:
		return 0
	return clampi(int(round(float(count) * 0.18)), 1, count)

func _swarm_count(wave: int, count: int) -> int:
	if wave < swarm_wave_start or count <= 0:
		return 0
	return clampi(int(round(float(count) * 0.2)), 1, count)

func _mantis_count(wave: int, count: int) -> int:
	if wave < 2 or count <= 0:
		return 0
	var chance := clampf(mantis_chance_start + float(wave - 2) * mantis_chance_per_wave, 0.0, mantis_chance_max)
	return clampi(int(round(float(count) * chance)), 1, count)

func _sentinel_count(wave: int, count: int) -> int:
	if wave < sentinel_wave_start or count <= 0:
		return 0
	var chance := clampf(sentinel_chance_start + float(wave - sentinel_wave_start) * sentinel_chance_per_wave,
		0.0, sentinel_chance_max)
	return clampi(int(round(float(count) * chance)), 1, count)

func _health_multiplier(wave: int) -> float:
	var value := 1.0 + float(maxi(wave, 1) - 1) * health_growth
	if _is_elite_wave(wave):
		value *= elite_health_multiplier
	return value

func _damage_multiplier(wave: int) -> float:
	var value := 1.0 + float(maxi(wave, 1) - 1) * damage_growth
	if _is_elite_wave(wave):
		value *= elite_damage_multiplier
	return value

func _speed_multiplier(wave: int) -> float:
	return minf(1.4, 1.0 + float(maxi(wave, 1) - 1) * speed_growth)

func _spawn_enemy(angle: float, wave: int, kind: StringName,
		health_multiplier: float, damage_multiplier: float, speed_multiplier: float, spawn_position: Variant = null) -> void:
	var scene := MireBruteScene
	var kind_name := "MireBrute"
	var speed_range := mire_brute_speed
	match kind:
		KIND_ASP:
			scene = LacquerAspScene
			kind_name = "LacquerAsp"
			speed_range = Vector2(2.8, 3.6)
		KIND_TWIN:
			scene = VotiveTwinScene
			kind_name = "VotiveTwin"
			speed_range = Vector2(3.0, 3.5)
		KIND_BACKSPOOL:
			scene = BackspoolScene
			kind_name = "Backspool"
			speed_range = Vector2(2.4, 3.2)
		KIND_SKATER:
			scene = GloamSkaterScene
			kind_name = "GloamSkater"
			speed_range = Vector2(3.0, 4.0)
		KIND_CANNONEER:
			scene = SporeCannoneerScene
			kind_name = "SporeCannoneer"
			speed_range = Vector2(1.6, 2.4)
		KIND_REAVER:
			scene = PhantomReaverScene
			kind_name = "PhantomReaver"
			speed_range = phantom_reaver_speed
		KIND_SWARM:
			scene = ShardSwarmScene
			kind_name = "ShardSwarm"
			speed_range = shard_swarm_speed
		KIND_SENTINEL:
			scene = SunlanceSentinelScene
			kind_name = "SunlanceSentinel"
			speed_range = sunlance_sentinel_speed
		KIND_MANTIS:
			scene = StormMantisScene
			kind_name = "StormMantis"
			speed_range = storm_mantis_speed
	var enemy := scene.instantiate() as Node3D
	_counter += 1
	enemy.name = "%sWave%02dUnit%03d" % [kind_name, wave, _counter]

	var base_health := float(enemy.get("max_health"))
	enemy.set("max_health", base_health * health_multiplier)
	enemy.set("health", base_health * health_multiplier)
	enemy.set("travel_speed", _rng.randf_range(speed_range.x, speed_range.y) * speed_multiplier)
	enemy.set("attack_damage", float(enemy.get("attack_damage")) * damage_multiplier)

	if kind == KIND_SWARM:
		enemy.set("fragment_damage", float(enemy.get("fragment_damage")) * damage_multiplier)

	add_child(enemy)
	enemy.global_position = _spawn_point(angle, _counter) if spawn_position == null else spawn_position
	_register_enemy(enemy)
	if kind == KIND_TWIN:
		var previous: WeakRef = _unpaired_twins.get(wave)
		var partner: Node3D = previous.get_ref() as Node3D if previous != null else null
		if is_instance_valid(partner) and partner.is_alive():
			enemy.pair_with(partner)
			_unpaired_twins.erase(wave)
		else:
			_unpaired_twins[wave] = weakref(enemy)
	enemies_changed.emit(get_remaining_enemies(), _wave_total)

func _spawn_point(angle: float, index: int) -> Vector3:
	var radius := spawn_radius * _rng.randf_range(0.94, 1.0)
	var point := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
	if _navigation != null and is_instance_valid(_navigation) and _navigation.has_method("is_initialized") and _navigation.is_initialized():
		for attempt in 8:
			var candidate := point
			if attempt > 0:
				var shift := _rng.randf_range(-0.06, 0.06)
				candidate = Vector3(cos(angle + shift) * radius, 0.0, sin(angle + shift) * radius)
			candidate.y = float(_navigation.height_at(candidate))
			if not _navigation.has_method("is_walkable_at") or _navigation.is_walkable_at(candidate):
				return candidate
		point.y = float(_navigation.height_at(point))
		return point
	var lane := _lane_fallback(index)
	if lane != null:
		return lane.global_position
	point.y = 0.2
	return point

func _lane_fallback(index: int) -> Node3D:
	if _lanes.is_empty():
		return null
	var lane: Node3D = _lanes[index % _lanes.size()]
	var marker := lane.get_node_or_null("EnemySpawn") as Node3D
	return marker if marker != null else lane

func _register_enemy(enemy: Node3D) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	_active_enemies.append(enemy)
	enemy.connect("defeated", _on_enemy_removed.bind(enemy), CONNECT_ONE_SHOT)
	enemy.tree_exiting.connect(_on_enemy_removed.bind(enemy), CONNECT_ONE_SHOT)

func _on_enemy_removed(enemy: Node3D) -> void:
	if _active_enemies.has(enemy):
		_active_enemies.erase(enemy)
		enemies_changed.emit(get_remaining_enemies(), _wave_total)

func _prune_active() -> void:
	var changed := false
	for index in range(_active_enemies.size() - 1, -1, -1):
		var enemy := _active_enemies[index]
		if enemy == null or not is_instance_valid(enemy) or enemy.is_queued_for_deletion():
			_active_enemies.remove_at(index)
			changed = true
	if changed:
		enemies_changed.emit(get_remaining_enemies(), _wave_total)

func _on_habitat_destroyed() -> void:
	_trigger_game_over()

func _trigger_game_over() -> void:
	if _game_over:
		return
	_pending_spawns.clear()
	_game_over = true
	_phase = PHASE_GAME_OVER
	for enemy in _active_enemies:
		if not is_instance_valid(enemy):
			continue
		var navigator := enemy.get_node_or_null("Navigator")
		if navigator != null and navigator.has_method("stop"):
			navigator.stop()
	_active_enemies.clear()
	phase_changed.emit(_phase)
	enemies_changed.emit(0, 0)
	game_over.emit(_wave)

func is_game_over() -> bool:
	return _game_over

func get_phase() -> StringName:
	return _phase

func get_wave() -> int:
	return _wave

func get_next_wave() -> int:
	return _wave + 1

func get_phase_time_remaining() -> float:
	return _phase_timer if _phase == PHASE_PREPARATION else 0.0

func get_time_until_next_wave() -> float:
	return get_phase_time_remaining()

func get_remaining_enemies() -> int:
	return _active_enemies.size() + _pending_spawns.size()

func get_active_enemies() -> Array[Node3D]:
	var copy: Array[Node3D] = []
	copy.assign(_active_enemies)
	return copy

func get_wave_total() -> int:
	return _wave_total

func get_habitat() -> Node3D:
	return _habitat if _habitat != null and is_instance_valid(_habitat) else null

## Skips the current preparation countdown. Useful for debugging and tests.
func skip_preparation() -> void:
	if _phase == PHASE_PREPARATION and not _game_over:
		_phase_timer = 0.0

func restart_game() -> void:
	get_tree().call_deferred("reload_current_scene")

## Cached positions are shared by intel, warnings and the eventual spawns.
func get_spawn_plan(wave: int) -> Array:
	if not _navigation_ready():
		return []
	if _spawn_plans.has(wave):
		for entry in _spawn_plans[wave]:
			_validate_spawn(entry)
		return _spawn_plans[wave]
	var random := RandomNumberGenerator.new()
	random.seed = hash(str(get_path()) + str(wave))
	var start := random.randf_range(0, TAU)
	var pattern := wave_pattern(wave)
	var count := wave_enemy_count(wave)
	var plan: Array = []
	for i in count:
		var fronts := 3 if pattern == "MULTI-FRONT" else 1
		var batch := mini(2, i * 3 / maxi(count, 1)) if pattern == "REINFORCEMENTS" else 0
		var angle := start + TAU * float(i % fronts) / fronts + float(batch) * 0.65 + random.randf_range(-0.18, 0.18)
		var entry := {"angle": angle, "position": null}
		_validate_spawn(entry)
		plan.append(entry)
	_spawn_plans[wave] = plan
	return plan

func get_attack_directions(wave: int) -> String:
	var names := PackedStringArray()
	for entry in get_spawn_plan(wave):
		if entry["position"] == null:
			continue
		var point: Vector3 = entry["position"]
		var sector := posmod(roundi(atan2(point.z, point.x) / (PI / 4.0)), 8)
		var direction: String = ["E", "SE", "S", "SW", "W", "NW", "N", "NE"][sector]
		if not names.has(direction):
			names.append(direction)
	return "/".join(names) if not names.is_empty() else "AWAITING VALID SPAWNS"

func _update_spawn_warnings(delta: float) -> void:
	var online := false
	for array in get_tree().get_nodes_in_group("communications_arrays"):
		if array.has_method("provides_intel") and array.provides_intel():
			online = true
	var show := _navigation_ready() and online and _phase == PHASE_PREPARATION and not _game_over
	if not show:
		for marker in _warnings:
			marker.queue_free()
		_warnings.clear()
		_warning_wave = -1
		return
	var plan := get_spawn_plan(get_next_wave())
	var signature := str(plan)
	if _warning_wave != get_next_wave() or signature != _warning_signature:
		for marker in _warnings:
			marker.queue_free()
		_warnings.clear()
		_warning_signature = signature
		_warning_wave = get_next_wave()
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(1.0, 0.25, 0.12)
		for entry in plan:
			if entry["position"] == null:
				continue
			var marker := MeshInstance3D.new()
			var ring := TorusMesh.new()
			ring.inner_radius = 0.9
			ring.outer_radius = 1.1
			marker.mesh = ring
			marker.material_override = material
			marker.set_meta(&"selection_ignore", true)
			add_child(marker)
			marker.global_position = entry["position"] + Vector3.UP * 0.25
			_warnings.append(marker)
	_warning_clock += delta
	for marker in _warnings:
		marker.scale = Vector3.ONE * (1.0 + 0.25 * sin(_warning_clock * 5.0))
		marker.rotation.y += delta

func _navigation_ready() -> bool:
	return is_instance_valid(_navigation) and _navigation.is_initialized()

func _validate_spawn(entry: Dictionary) -> void:
	var current: Variant = entry["position"]
	if current != null and _navigation.is_walkable_at(current):
		current.y = float(_navigation.height_at(current))
		entry["position"] = current
		return
	entry["position"] = null
	# Search the intended sector deterministically; never accept the final
	# failed probe or cache a fallback before the navigation grid exists.
	for step in 17:
		var offset := 0.04 * float((step + 1) / 2) * (-1.0 if step % 2 else 1.0)
		var angle := float(entry["angle"]) + offset
		for radius_scale in [0.97, 0.94, 0.90]:
			var point := Vector3(cos(angle), 0, sin(angle)) * spawn_radius * float(radius_scale)
			if _navigation.is_walkable_at(point):
				point.y = float(_navigation.height_at(point))
				if is_finite(point.y):
					entry["position"] = point
					return

	# A blocked approach must not stall the whole wave when another edge is
	# usable. Prefer the original sector above, then sweep the full perimeter.
	for step in range(1, 257):
		var angle := float(entry["angle"]) + TAU * float(step) / 256.0
		for radius_scale in [0.97, 0.94, 0.90]:
			var point := Vector3(cos(angle), 0, sin(angle)) * spawn_radius * float(radius_scale)
			if not _navigation.is_walkable_at(point):
				continue
			point.y = float(_navigation.height_at(point))
			if is_finite(point.y):
				entry["position"] = point
				return
