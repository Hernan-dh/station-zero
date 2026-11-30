extends Node3D
## Damageable Mire Brute moved by the shared enemy navigator.
## The Arc Launcher finds it through the "enemies" group and calls take_damage().

signal health_changed(current: float, maximum: float)
signal defeated

const ENEMY_GROUP := &"enemies"
const NavigatorScript = preload("res://scripts/components/enemy_navigator.gd")

@export var vapor_enabled := true:
	set(value):
		vapor_enabled = value
		if is_node_ready():
			$ToxicVapor.emitting = value
@export_range(0.1, 20.0) var travel_speed := 2.5
@export var max_health := 100.0
@export var health := 100.0
@export var aim_height := 1.7

var _player: AnimationPlayer
var _idle_clip := &""
var _lumber_clip := &""
var _navigator: Node
var _defeated := false

func _ready() -> void:
	max_health = maxf(max_health, 1.0)
	health = clampf(health, 0.0, max_health)
	add_to_group(ENEMY_GROUP)
	$ToxicVapor.emitting = vapor_enabled
	_setup_animation()
	_setup_navigation()
	_sync_animation()

func is_traveling() -> bool:
	return _navigator != null and _navigator.is_moving()

func is_alive() -> bool:
	return not _defeated and health > 0.0

func get_aim_position() -> Vector3:
	return to_global(Vector3(0.0, aim_height, 0.0))

func take_damage(amount: float) -> void:
	if _defeated or amount <= 0.0:
		return
	health = maxf(0.0, health - amount)
	health_changed.emit(health, max_health)
	if health <= 0.0:
		_defeat()

func _defeat() -> void:
	if _defeated:
		return
	_defeated = true
	if _navigator != null:
		_navigator.stop()
	vapor_enabled = false
	if _player != null:
		_player.stop()
	remove_from_group(ENEMY_GROUP)
	defeated.emit()
	queue_free()

func _setup_animation() -> void:
	_player = find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _player == null:
		return
	for clip in _player.get_animation_list():
		if clip.ends_with("Idle") or clip.ends_with("Lumber"):
			_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		if clip.ends_with("Idle"):
			_idle_clip = clip
		elif clip.ends_with("Lumber"):
			_lumber_clip = clip
	if _idle_clip != &"":
		_player.play(_idle_clip)

func _setup_navigation() -> void:
	_navigator = get_node_or_null("Navigator")
	if _navigator == null:
		_navigator = NavigatorScript.new()
		_navigator.name = "Navigator"
		_navigator.ground_offset = 0.14
		add_child(_navigator)
	_navigator.state_changed.connect(_on_navigation_state_changed)

func _on_navigation_state_changed(_state: StringName) -> void:
	_sync_animation()

func _sync_animation() -> void:
	if _player == null:
		return
	var active: bool = _navigator != null and (_navigator.is_moving() or _navigator.is_attacking())
	var clip := _lumber_clip if active else _idle_clip
	if clip != &"" and _player.current_animation != clip:
		_player.play(clip)
