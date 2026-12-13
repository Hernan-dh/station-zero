extends Node
## A bounded three-second world-space track, replayed in reverse by Backspool.
const Status = preload("res://scripts/components/status_effect.gd")
const Targeting = preload("res://scripts/components/combat_targeting.gd")
var samples: Array[Dictionary] = []
var clock := 0.0
var _playback: Array[Dictionary] = []
var _cursor := 0.0
var _unit: Node3D

func _ready() -> void:
	_unit = get_parent()
	process_physics_priority = 100

func _physics_process(delta: float) -> void:
	if not Targeting.is_alive(_unit):
		return
	clock += delta
	if not _playback.is_empty():
		_cursor -= delta * 4.0
		if _cursor <= float(_playback[0].time) + 0.00001:
			for entry in range(_playback.size() - 2, -1, -1):
				if not _move_to(_playback[entry].position):
					break
			_finish()
			return
		while _playback.size() > 1 and float(_playback[-2].time) >= _cursor:
			if not _move_to(_playback[-2].position):
				_finish()
				return
			_playback.pop_back()
		if _playback.size() <= 1:
			_move_to(_playback[0].position)
			_finish()
			return
		var a: Dictionary = _playback[-2]
		var b: Dictionary = _playback[-1]
		var weight := clampf((_cursor - float(a.time)) / maxf(0.0001, float(b.time) - float(a.time)), 0, 1)
		if not _move_to((a.position as Vector3).lerp(b.position, weight)):
			_finish()
		return
	samples.append({"time": clock, "position": _unit.global_position})
	while samples.size() > 1 and float(samples[1].time) < clock - 3.0:
		samples.pop_front()
	if samples.size() > 1 and float(samples[0].time) < clock - 3.0:
		var cutoff := clock - 3.0
		var weight := (cutoff - float(samples[0].time)) / (float(samples[1].time) - float(samples[0].time))
		samples[0] = {"time": cutoff, "position": (samples[0].position as Vector3).lerp(samples[1].position, weight)}

func can_rewind() -> bool:
	return _playback.is_empty() and samples.size() > 1 and clock - float(samples[0].time) >= 2.95 and _unit.travel_speed > 0.0

func rewind() -> bool:
	if not can_rewind():
		return false
	_playback = samples.duplicate(true)
	_playback.append({"time": clock, "position": _unit.global_position})
	_cursor = clock
	var effect := preload("res://scripts/components/recall_track_effect.gd").new()
	_unit.get_parent().add_child(effect)
	effect.top_level = true
	effect.global_transform = Transform3D.IDENTITY
	effect.set_meta(&"selection_ignore", true)
	effect.setup(_unit, _playback)
	var stun := Status.new()
	stun.id = &"backspool_rewind"
	stun.duration = 0.85
	stun.stun = true
	_unit.add_status_effect(stun)
	return true

func _move_to(point: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(_unit.get_aim_position(), point + Vector3.UP * _unit.aim_height, 1)
	query.exclude = Targeting._sight_exclusions(_unit, _unit)
	query.hit_from_inside = true
	if not _unit.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return false
	_unit.global_position = point
	return true

func _finish() -> void:
	_playback.clear()
	samples.clear()
	_unit.remove_status_effect(&"backspool_rewind")
	var navigator := _unit.get_node_or_null("Navigator")
	if navigator != null:
		navigator.set("_path", PackedVector3Array())
		navigator.set("_repath_timer", 0.0)
