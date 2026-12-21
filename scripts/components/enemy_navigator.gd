extends Node
## Reusable ground and flight locomotion for units that use the battlefield grid.
##
## The navigator only moves its parent: it asks the shared navigation grid for a
## route, follows terrain or flight height, turns, keeps neighbours apart and
## exposes how far it has got. Combat decisions, attack cooldowns and damage are
## owned by the unit itself. Combat can hand the navigator an encountered unit
## as a focus target; the navigator then closes to the unit's attack range while
## retaining all movement responsibilities.

signal state_changed(state: StringName)

enum State { IDLE, MOVING, ATTACKING, BLOCKED }
## The direction the unit model faces in its own local space. The navigator
## rotates the actor so this axis points along travel or at the attack target.
enum ForwardAxis { POSITIVE_Z, NEGATIVE_Z, POSITIVE_X, NEGATIVE_X }

const NAV_GROUP := &"battlefield_navigation"
const ENEMY_GROUP := &"enemies"
const TargetQuery = preload("res://scripts/components/combat_targeting.gd")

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
@export var forward_axis: ForwardAxis = ForwardAxis.NEGATIVE_Z
@export_range(0.0, 6.0) var separation_radius := 1.5
@export_range(0.0, 8.0) var separation_speed := 2.2

@export_range(1.0, 60.0) var pursuit_timeout := 12.0
@export_range(1.0, 30.0) var unreachable_retry_delay := 6.0
var _rejected_targets: Dictionary = {}
var _pursuit_time := 0.0
var _route_target_position := Vector3.INF
var _failed_routes := 0

var _actor: Node3D
var _navigation: Node
var _state: State = State.IDLE
var _path := PackedVector3Array()
var _path_index := 0
var _objective_target: Node3D
var _focus_target: Node3D
var _repath_timer := 0.0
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
	_objective_target = null
	_focus_target = null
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

## The navigation objective (Habitat or blocking structure), independent of any
## hostile unit the combat controller has asked the navigator to focus on.
func get_objective_target() -> Node3D:
	return _objective_target if _is_target_available(_objective_target) else null

func get_focus_target() -> Node3D:
	return _focus_target if _is_target_available(_focus_target) else null

func get_attack_target() -> Node3D:
	var focus := get_focus_target()
	return focus if focus != null else get_objective_target()

## Combat hands an encountered hostile unit to navigation. The navigator closes
## to attack range but never applies damage or manages cooldowns itself.
func set_focus_target(target: Node3D) -> void:
	if _focus_target == target:
		return
	_focus_target = target if _is_target_available(target) and can_pursue(target) else null
	_pursuit_time = 0.0
	_failed_routes = 0
	_route_target_position = Vector3.INF
	_path.clear()
	_path_index = 0
	_repath_timer = 0.0
	_nav_version = -1
	if _focus_target == null:
		_objective_target = null

func clear_focus_target() -> void:
	set_focus_target(null)

func _physics_process(delta: float) -> void:
	if not enabled or not _started or not is_instance_valid(_actor):
		return
	if _navigation == null or not is_instance_valid(_navigation):
		_navigation = get_tree().get_first_node_in_group(NAV_GROUP)
	if _navigation == null or not _navigation.is_initialized():
		return

	for id in _rejected_targets.keys():
		_rejected_targets[id] = float(_rejected_targets[id]) - delta
		if float(_rejected_targets[id]) <= 0.0:
			_rejected_targets.erase(id)
	var focus := get_focus_target()
	if focus != null and _move_speed() > 0.0:
		_pursuit_time = 0.0 if _can_engage(focus) else _pursuit_time + delta
		if _pursuit_time >= pursuit_timeout:
			_abandon_focus()
	_bob_time += delta * bob_speed
	var version: int = _navigation.get_version()
	var needs_route := version != _nav_version or _route_invalid()
	if not needs_route and _repath_timer <= 0.0:
		var target := get_attack_target()
		if target != null:
			needs_route = not _can_engage(target) and (_state != State.MOVING or TargetQuery.aim_point(target).distance_squared_to(_route_target_position) > 0.75 * 0.75)
		else:
			needs_route = true
	if needs_route:
		_request_route()
		_repath_timer = repath_interval
		_nav_version = version
	_repath_timer -= delta

	if _state == State.ATTACKING:
		_update_engagement(delta)
		_apply_separation(delta)
		return
	if _state != State.MOVING or _path.is_empty():
		if flying and _state == State.IDLE:
			_actor.global_position.y = _navigation.flight_height(_actor.global_position, hover_height + sin(_bob_time) * bob_amplitude, _actor_rids())
		_apply_separation(delta)
		return
	var combat_target := get_attack_target()
	if combat_target != null and _can_engage(combat_target):
		_path.clear()
		_set_state(State.ATTACKING)
		return
	_follow_path(delta)
	_apply_separation(delta)

func _route_invalid() -> bool:
	if _state == State.BLOCKED:
		return false
	if _state == State.ATTACKING:
		return get_attack_target() == null
	return _path.is_empty()

func _request_route() -> void:
	var focus := get_focus_target()
	if focus != null:
		_focus_target = focus
		_route_target_position = TargetQuery.aim_point(focus)
		if _can_engage(focus):
			_path.clear()
			_set_state(State.ATTACKING)
			return
		_path = _path_to_focus(focus)
		_path_index = 0
		if _can_engage(focus):
			_path.clear()
			_set_state(State.ATTACKING)
		elif _path.is_empty():
			_failed_routes += 1
			if _failed_routes >= 2:
				_abandon_focus()
				_request_route()
				return
			_set_state(State.BLOCKED)
		else:
			_failed_routes = 0
			_set_state(State.MOVING)
		return

	_focus_target = null
	if TargetQuery.Faction.are_friendly(TargetQuery.faction_of(_actor), TargetQuery.Faction.ALLY):
		_objective_target = null
		_path.clear()
		if "has_rally_point" in _actor and _actor.has_rally_point:
			var point: Vector3 = _actor.rally_point
			if Vector2(point.x - _actor.global_position.x, point.z - _actor.global_position.z).length() > 0.8:
				_path = _navigation.path_to_point(_actor.global_position, point, flying)
				_path_index = 0
				_set_state(State.MOVING if not _path.is_empty() else State.BLOCKED)
				return
		_set_state(State.IDLE)
		return
	var route: Dictionary = _navigation.request_route(_actor.global_position, flying)
	_objective_target = route.get("attack_target") as Node3D
	_path = route.get("path", PackedVector3Array())
	_path_index = 0
	if _objective_target != null and _can_engage(_objective_target):
		_path.clear()
		_set_state(State.ATTACKING)
		return
	if _objective_target != null and _distance_to_target(_objective_target) <= _attack_range() and not _can_engage(_objective_target):
		_path = _path_to_focus(_objective_target)
	if _path.is_empty():
		_set_state(State.BLOCKED)
		return
	_set_state(State.MOVING)

func _path_to_focus(target: Node3D) -> PackedVector3Array:
	var point := TargetQuery.aim_point(target)
	var from := _actor.global_position
	var base_angle := atan2(from.z - point.z, from.x - point.x)
	var best := PackedVector3Array()
	# Sample attack positions around the target, then use the shared obstacle
	# graph to reach them. A visible position can be on the far side of a wall.
	for i in 12:
		var angle := base_angle + TAU * float(i) / 12.0
		var candidate := point + Vector3(cos(angle), 0, sin(angle)) * maxf(_attack_range() * 0.75, 0.5)
		candidate.y = _navigation.height_at(candidate) + (hover_height if flying else ground_offset)
		var eye := candidate + Vector3.UP * float(_actor.get("aim_height"))
		if _requires_sight() and not TargetQuery.has_line_of_sight(_actor, target, eye):
			continue
		var path: PackedVector3Array = _navigation.path_to_point(from, candidate, flying)
		if path.is_empty():
			continue
		return path
	return best

func _requires_sight() -> bool:
	return "requires_line_of_sight" in _actor and bool(_actor.get("requires_line_of_sight"))

func _can_engage(target: Node3D) -> bool:
	return _distance_to_target(target) <= _attack_range() and (not _requires_sight() or TargetQuery.has_line_of_sight(_actor, target))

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
		if not flying and _navigation.has_method("is_walkable_at") and not _navigation.is_walkable_at(next):
			var x_only := _actor.global_position + Vector3(step * direction.x, 0.0, 0.0)
			var z_only := _actor.global_position + Vector3(0.0, 0.0, step * direction.z)
			if _navigation.is_walkable_at(x_only):
				next = x_only
			elif _navigation.is_walkable_at(z_only):
				next = z_only
			else:
				_path.clear()
				_set_state(State.BLOCKED)
				return
		_face(direction)
		if flying:
			next.y = _navigation.flight_height(next, hover_height + sin(_bob_time) * bob_amplitude, _actor_rids())
		else:
			next.y = _navigation.height_at(next) + ground_offset
		_actor.global_position = next
		remaining -= step / maxf(speed, 0.001)
	if _path_index >= _path.size():
		_path.clear()
		if get_attack_target() != null:
			_set_state(State.ATTACKING)
		else:
			_set_state(State.BLOCKED)

func _update_engagement(delta: float) -> void:
	var target := get_attack_target()
	if target == null:
		_request_route()
		return
	var point := TargetQuery.aim_point(target)
	var offset := point - _actor.global_position
	var flat := Vector3(offset.x, 0.0, offset.z)
	if flat.length_squared() > 0.0001:
		_face(flat.normalized())
	var distance := _distance_to_target(target)
	if not _can_engage(target):
		# The target may have moved or a rebuild may have opened a route; ask
		# again, but never apply damage from outside the unit's attack range.
		if _repath_timer <= 0.0:
			_request_route()
			_repath_timer = repath_interval
		return
	if flying:
		_actor.global_position.y = lerpf(_actor.global_position.y,
			_navigation.flight_height(_actor.global_position, hover_height + sin(_bob_time) * bob_amplitude, _actor_rids()),
			clampf(delta * 5.0, 0.0, 1.0))

func _distance_to_target(target: Node3D) -> float:
	if target == null or not is_instance_valid(target):
		return INF
	if target == _objective_target and _focus_target == null:
		return _navigation.distance_to_structure(target, _actor.global_position)
	return TargetQuery.distance_between(_actor, target)

func _attack_range() -> float:
	if _actor != null and _actor.has_method("get_attack_range"):
		return maxf(0.0, float(_actor.call("get_attack_range")))
	if _actor != null and "attack_range" in _actor:
		return maxf(0.0, float(_actor.get("attack_range")))
	return 2.8

func _is_target_available(target) -> bool:
	if target == null or not is_instance_valid(target) or not target.is_inside_tree():
		return false
	if target.has_method("is_alive"):
		return bool(target.call("is_alive"))
	return true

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
	for other in get_tree().get_nodes_in_group("combat_units"):
		if not TargetQuery.Faction.are_friendly(TargetQuery.faction_of(_actor), TargetQuery.faction_of(other)):
			continue
		if "flying" in other and bool(other.get("flying")) != flying:
			continue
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
	var target := get_attack_target()
	if _state == State.ATTACKING and target != null:
		var to_target := TargetQuery.aim_point(target) - _actor.global_position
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
	var desired := atan2(flat.x, flat.z) - _forward_yaw_offset()
	var current := _actor.rotation.y
	# Keep the turn in the shortest direction when the desired angle wraps.
	desired = current + wrapf(desired - current, -PI, PI)
	_actor.rotation.y = rotate_toward(current, desired, deg_to_rad(turn_speed) * get_physics_process_delta_time())

## Yaw of the model's local forward axis, measured the same way as atan2(x, z).
func _forward_yaw_offset() -> float:
	match forward_axis:
		ForwardAxis.NEGATIVE_Z:
			return PI
		ForwardAxis.POSITIVE_X:
			return PI * 0.5
		ForwardAxis.NEGATIVE_X:
			return -PI * 0.5
		_:
			return 0.0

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

## Combat skips failed targets until a short retry window expires.
func can_pursue(target: Node3D) -> bool:
	return is_instance_valid(target) and not _rejected_targets.has(target.get_instance_id())

func _abandon_focus() -> void:
	if is_instance_valid(_focus_target):
		_rejected_targets[_focus_target.get_instance_id()] = unreachable_retry_delay
	set_focus_target(null)
