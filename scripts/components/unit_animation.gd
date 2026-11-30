extends Node

signal state_changed(state: StringName)
signal attack_impact
signal death_finished

const IDLE := &"idle"
const MOVEMENT := &"movement"
const ATTACK := &"attack"
const DEATH := &"death"

const DEFAULT_KEYS := {
	IDLE: ["idle"],
	MOVEMENT: ["movement", "move", "walk", "run", "lumber", "flight", "fly"],
	ATTACK: ["attack", "strike", "slam", "shoot", "cast", "fire"],
	DEATH: ["death", "die", "dead", "defeat"],
}

var _unit: Node3D
var _player: AnimationPlayer
var _clips: Dictionary = {}
var _state: StringName = IDLE
var _locked := false
var _impact_pending := false
var _impact_timer := 0.0
var _attack_active := false
var _death_sent := false

func setup(unit: Node3D, aliases: Dictionary = {}) -> void:
	_unit = unit
	_player = unit.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _player == null:
		return
	_clips = _resolve_clips(aliases)
	_configure_loops()
	if not _player.animation_finished.is_connected(_on_animation_finished):
		_player.animation_finished.connect(_on_animation_finished)
	_set_state(IDLE, true)

func has_clip(state: StringName) -> bool:
	return _clips.has(state)

func has_death_clip() -> bool:
	return _clips.has(DEATH)

func get_state() -> StringName:
	return _state

func is_locked() -> bool:
	return _locked

func is_attack_active() -> bool:
	return _attack_active

func sync(moving: bool, attacking: bool) -> void:
	if _locked or _player == null or _attack_active:
		return
	if attacking:
		_set_state(ATTACK)
	elif moving:
		_set_state(MOVEMENT)
	else:
		_set_state(IDLE)

func play_attack(impact_fraction := 0.38) -> bool:
	if _locked or _player == null or not _clips.has(ATTACK):
		return false
	var animation := _player.get_animation(_clips[ATTACK])
	_impact_timer = maxf(0.03, animation.length * clampf(impact_fraction, 0.05, 0.95))
	_impact_pending = true
	_attack_active = true
	_set_state(ATTACK, true)
	return true

## Stops an attack that was interrupted (stun, death or a lost target) before
## its impact frame. Damage queued for that swing is discarded.
func cancel_attack() -> void:
	if not _attack_active and not _impact_pending:
		return
	_attack_active = false
	_impact_pending = false
	_impact_timer = 0.0
	if not _locked and _state == ATTACK:
		_set_state(IDLE, true)

func play_death() -> bool:
	if _locked:
		return _clips.has(DEATH)
	_locked = true
	_impact_pending = false
	_attack_active = false
	if not _clips.has(DEATH):
		_state = DEATH
		if _player != null:
			_player.stop()
		state_changed.emit(_state)
		return false
	_set_state(DEATH, true)
	return true

func _process(delta: float) -> void:
	if not _impact_pending:
		return
	_impact_timer -= delta
	if _impact_timer > 0.0:
		return
	_impact_pending = false
	attack_impact.emit()

func _set_state(next: StringName, restart := false) -> void:
	if _locked and next != DEATH:
		return
	if _state == next and not restart:
		return
	_state = next
	var clip := _clip_for(next)
	var looping := next == IDLE or next == MOVEMENT
	if clip == &"":
		if _player != null:
			_player.stop()
		state_changed.emit(_state)
		return
	if _player.current_animation == clip:
		if restart:
			_player.seek(0.0, true)
			_player.play(clip)
	else:
		_player.play(clip)
	if looping:
		_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	state_changed.emit(_state)

func _clip_for(state: StringName) -> StringName:
	if _clips.has(state):
		return _clips[state]
	if state == ATTACK:
		if _clips.has(MOVEMENT):
			return _clips[MOVEMENT]
		if _clips.has(IDLE):
			return _clips[IDLE]
	if state == MOVEMENT and _clips.has(IDLE):
		return _clips[IDLE]
	if state == IDLE and _clips.has(MOVEMENT):
		return _clips[MOVEMENT]
	return &""

func _on_animation_finished(_animation_name: StringName) -> void:
	if _state == ATTACK:
		_attack_active = false
		if _impact_pending:
			_impact_pending = false
			attack_impact.emit()
	elif _state == DEATH and not _death_sent:
		_death_sent = true
		death_finished.emit()

func _resolve_clips(aliases: Dictionary) -> Dictionary:
	var clip_list := _player.get_animation_list()
	var result := {}
	for state in [IDLE, MOVEMENT, ATTACK, DEATH]:
		var wanted: Array = []
		var override: Variant = aliases.get(String(state), [])
		if override is Array:
			wanted.append_array(override)
		elif override is String or override is StringName:
			wanted.append(override)
		wanted.append_array(DEFAULT_KEYS[state])
		var clip := _find_clip(clip_list, wanted)
		if clip != &"":
			result[state] = clip
	return result

func _find_clip(clip_list: PackedStringArray, wanted: Array) -> StringName:
	for key in wanted:
		var needle := String(key).to_lower()
		for clip in clip_list:
			var name := String(clip).to_lower()
			if name == needle or name.ends_with(needle):
				return clip
	for key in wanted:
		var needle := String(key).to_lower()
		for clip in clip_list:
			if String(clip).to_lower().contains(needle):
				return clip
	return &""

func _configure_loops() -> void:
	for state in _clips:
		var animation := _player.get_animation(_clips[state])
		if state == IDLE or state == MOVEMENT:
			animation.loop_mode = Animation.LOOP_LINEAR
		else:
			animation.loop_mode = Animation.LOOP_NONE
