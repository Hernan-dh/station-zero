extends Node
## Reusable enemy locomotion. Each actor keeps its own speed, animation and
## combat stats; this node only asks the battlefield navigation grid for a route
## and moves its parent along it. Ground actors follow terrain height, flyers
## clear obstacles, and either type attacks the structure that blocks its way.

signal state_changed(state: StringName)
signal attacked(target: Node3D)

enum State { IDLE, MOVING, ATTACKING, BLOCKED }

const NAV_GROUP := &"battlefield_navigation"
const ENEMY_GROUP := &"enemies"
const StructureHealthScript = preload("res://scripts/components/structure_health.gd")
const DamageableStructureScript = preload("res://scripts/components/damageable_structure.gd")

const MOVING := &"moving"
const ATTACKING := &"attacking"
const BLOCKED := &"blocked"
const IDLE := &"idle"

@export var enabled := true
@export var flying := false
@export_range(0.1, 20.0) var move_speed := 2.5
@export_range(0.0, 8.0) var hover_height := 0.0
@export_range(0.0, 1.0) var bob_amplitude := 0.0
@export_range(0.0, 6.0) var bob_speed := 0.0
@export_range(-1.0, 2.0) var ground_offset := 0.0
@export_range(0.1, 8.0) var repath_interval := 0.9
@export_range(0.05, 3.0) var waypoint_distance := 0.45
@export_range(1.0, 30.0) var turn_speed := 10.0
@export_range(0.2, 10.0) var attack_interval := 1.4
@export var attack_damage := 0.0
@export_range(0.5, 8.0) var attack_range := 2.8
@export_range(0.0, 6.0) var separation_radius := 1.5
@export_range(0.0, 8.0) var separation_speed := 2.2

var _actor: Node3D
var _navigation: Node
var _state: State = State.IDLE
var _path := PackedVector3Array()
var _path_index := 0
var _attack_target: Node3D
var _repath_timer := 0.0
var _attack_timer := 0.0
var _nav_version := -1
var _bob_time := 0.0
var _started := false

func _ready() -> void:
	_actor = get_parent() as Node3D
	add_to_group("enemy_navigators")
	_navigation = get_tree().get_first_node_in_group(NAV_GROUP)
	_repath_timer = randf() * repath_interval
	_started = true

func stop() -> void:
	enabled = false
	_path.clear()
	_attack_target = null
	_set_state(State.IDLE)

func is_moving() -> bool:
	return _state == State.MOVING

func is_attacking() -> bool:
	return _state == State.ATTACKING

func is_blocked() -> bool:
	return _state == State.BLOCKED

func get_state_name() -> StringName:
	match _state:
		State.MOVING:
			return MOVING
		State.ATTACKING:
			return ATTACKING
		State.BLOCKED:
			return BLOCKED
		_:
			return IDLE

func get_attack_target() -> Node3D:
	return _attack_target if is_instance_valid(_attack_target) and _attack_target.is_inside_tree() else null

func _physics_process(delta: float) -> void:
	if not enabled or not _started or not is_instance_valid(_actor):
		return
	if _navigation == null or not is_instance_valid(_navigation):
		_navigation = get_tree().get_first_node_in_group(NAV_GROUP)
	if _navigation == null or not _navigation.is_initialized():
		return

	_bob_time += delta * bob_speed
	var version: int = _navigation.get_version()
	var needs_route := version != _nav_version or _route_invalid()
	if not needs_route and _repath_timer <= 0.0:
		if _state == State.ATTACKING and _attack_target != null and is_instance_valid(_attack_target) and _attack_target.is_inside_tree():
			needs_route = _navigation.distance_to_structure(_attack_target, _actor.global_position) > attack_range
		else:
			needs_route = true
	if needs_route:
		_request_route()
		_repath_timer = repath_interval
		_nav_version = version
	_repath_timer -= delta

	if _state == State.ATTACKING:
		_update_attack(delta)
		_apply_separation(delta)
		return
	if _state != State.MOVING or _path.is_empty():
		return
	_follow_path(delta)
	_apply_separation(delta)

func _route_invalid() -> bool:
	if _state == State.BLOCKED:
		return false
	if _state == State.ATTACKING:
		return _attack_target == null or not is_instance_valid(_attack_target) or not _attack_target.is_inside_tree()
	return _path.is_empty()

func _request_route() -> void:
	var previous_target := _attack_target
	var was_attacking := _state == State.ATTACKING
	var route: Dictionary = _navigation.request_route(_actor.global_position, flying)
	_attack_target = route.get("attack_target") as Node3D
	if _attack_target != null:
		_health_for(_attack_target)
	_path = route.get("path", PackedVector3Array())
	_path_index = 0
	if _attack_target != previous_target or not was_attacking:
		_attack_timer = 0.0
	if was_attacking and _attack_target != null and _attack_target == previous_target and is_instance_valid(_attack_target):
		var in_range: bool = _navigation.distance_to_structure(_attack_target, _actor.global_position) <= attack_range
		if in_range:
			_path.clear()
			_set_state(State.ATTACKING)
			return
	if _path.is_empty():
		var in_range: bool = _attack_target != null and _navigation.distance_to_structure(_attack_target, _actor.global_position) <= attack_range
		_set_state(State.ATTACKING if in_range else State.BLOCKED)
		return
	_set_state(State.MOVING)

func _follow_path(delta: float) -> void:
	var remaining := delta
	var speed := _move_speed()
	if speed <= 0.001:
		return
	while remaining > 0.0 and _path_index < _path.size():
		var target := _path[_path_index]
		var flat_target := Vector3(target.x, _actor.global_position.y, target.z)
		var to_target := flat_target - _actor.global_position
		var distance := to_target.length()
		if distance <= waypoint_distance:
			_path_index += 1
			continue
		var step := minf(distance, speed * remaining)
		var direction := to_target / distance
		var next := _actor.global_position + direction * step
		_face(direction)
		if flying:
			next.y = _navigation.flight_height(next, hover_height + sin(_bob_time) * bob_amplitude, _actor_rids())
		else:
			next.y = _navigation.height_at(next) + ground_offset
		_actor.global_position = next
		remaining -= step / maxf(speed, 0.001)
	if _path_index >= _path.size():
		_path.clear()
		if _attack_target != null and is_instance_valid(_attack_target) and _attack_target.is_inside_tree():
			_set_state(State.ATTACKING)
		else:
			_set_state(State.BLOCKED)

func _update_attack(delta: float) -> void:
	if _attack_target == null or not is_instance_valid(_attack_target) or not _attack_target.is_inside_tree():
		_request_route()
		return
	var target := _attack_target as Node3D
	var offset := target.global_position - _actor.global_position
	var flat := Vector3(offset.x, 0.0, offset.z)
	if flat.length_squared() > 0.0001:
		_face(flat.normalized())
	var distance: float = _navigation.distance_to_structure(target, _actor.global_position)
	if distance > attack_range:
		# The blocker may have become reachable after a rebuild; ask again, but
		# never damage a structure from outside the attack range.
		_request_route()
		return
	if flying:
		_actor.global_position.y = lerpf(_actor.global_position.y,
			_navigation.flight_height(_actor.global_position, hover_height + sin(_bob_time) * bob_amplitude, _actor_rids()),
			clampf(delta * 5.0, 0.0, 1.0))
	_attack_timer -= delta
	if _attack_timer > 0.0:
		return
	var interval := attack_interval
	if _actor != null and _actor.has_method("get_effective_cooldown_rate"):
		interval /= maxf(float(_actor.call("get_effective_cooldown_rate")), 0.01)
	_attack_timer = interval
	if _actor != null and _actor.has_method("perform_basic_attack"):
		_actor.call("perform_basic_attack", target, attack_damage)
	elif attack_damage > 0.0:
		var health := _health_for(target)
		if health != null:
			health.take_damage(attack_damage, _actor)
	attacked.emit(target)

func _health_for(target: Node3D) -> Node:
	if target == null or not is_instance_valid(target):
		return null
	if target.has_method("take_damage"):
		return target
	if target.get_script() == null:
		target.set_script(DamageableStructureScript)
		if target.has_method("initialize_health"):
			target.initialize_health()
		return target
	var existing := target.get_node_or_null("StructureHealth")
	if existing != null and existing.has_method("take_damage"):
		return existing
	var component := StructureHealthScript.new()
	component.name = "StructureHealth"
	component.max_health = 80.0
	component.health = 80.0
	target.add_child(component)
	return component

func _move_speed() -> float:
	if _actor != null and _actor.has_method("get_effective_move_speed"):
		return maxf(0.0, float(_actor.call("get_effective_move_speed")))
	if _actor != null and "travel_speed" in _actor:
		return maxf(0.0, float(_actor.get("travel_speed")))
	return maxf(0.0, move_speed)

func _separation_vector() -> Vector3:
	if separation_radius <= 0.0:
		return Vector3.ZERO
	var push := Vector3.ZERO
	for other in get_tree().get_nodes_in_group(ENEMY_GROUP):
		if other == _actor or not other is Node3D or not is_instance_valid(other) or other.is_queued_for_deletion() or not other.is_inside_tree():
			continue
		var delta: Vector3 = _actor.global_position - (other as Node3D).global_position
		var flat := Vector3(delta.x, 0.0, delta.z)
		var distance := flat.length()
		if distance >= separation_radius:
			continue
		if distance < 0.001:
			var angle := fposmod(float(_actor.get_instance_id() * 13 + other.get_instance_id() * 7), TAU)
			flat = Vector3(cos(angle), 0.0, sin(angle))
			if _actor.get_instance_id() < other.get_instance_id():
				flat = -flat
			distance = 0.001
		push += flat.normalized() * (1.0 - distance / separation_radius)
	if push.length_squared() > 1.0:
		push = push.normalized()
	if _state == State.ATTACKING and _attack_target != null and is_instance_valid(_attack_target) and _attack_target.is_inside_tree():
		var to_target := _attack_target.global_position - _actor.global_position
		var away := Vector3(-to_target.x, 0.0, -to_target.z)
		if away.length_squared() > 0.0001:
			away = away.normalized()
			var outward := push.dot(away)
			if outward > 0.0:
				push -= away * outward
	return push

func _apply_separation(delta: float) -> void:
	if separation_radius <= 0.0 or separation_speed <= 0.0:
		return
	if _actor != null and _actor.has_method("is_stunned") and bool(_actor.call("is_stunned")):
		return
	var push := _separation_vector()
	if push.length_squared() < 0.000001:
		return
	var step := push * separation_speed * delta
	var next := _actor.global_position + step
	if not flying and _navigation.has_method("is_walkable_at") and not _navigation.is_walkable_at(next):
		var x_only := _actor.global_position + Vector3(step.x, 0.0, 0.0)
		var z_only := _actor.global_position + Vector3(0.0, 0.0, step.z)
		if _navigation.is_walkable_at(x_only):
			next = x_only
		elif _navigation.is_walkable_at(z_only):
			next = z_only
		else:
			return
	if flying:
		next.y = _navigation.flight_height(next, hover_height + sin(_bob_time) * bob_amplitude, _actor_rids())
	else:
		next.y = _navigation.height_at(next) + ground_offset
	_actor.global_position = next

func _face(direction: Vector3) -> void:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() <= 0.000001:
		return
	var desired := atan2(flat.x, flat.z)
	var current := _actor.rotation.y
	_actor.rotation.y = rotate_toward(current, desired, deg_to_rad(turn_speed) * get_physics_process_delta_time())

func _actor_rids() -> Array[RID]:
	var result: Array[RID] = []
	if _actor is CollisionObject3D:
		result.append((_actor as CollisionObject3D).get_rid())
	for child in _actor.find_children("*", "CollisionObject3D", true, false):
		result.append((child as CollisionObject3D).get_rid())
	return result

func _set_state(next: State) -> void:
	if _state == next:
		return
	_state = next
	state_changed.emit(get_state_name())
