extends Node3D
## Damageable flying Storm Mantis moved by the shared enemy navigator.
## The Arc Launcher finds it through the "enemies" group and calls take_damage().

signal health_changed(current: float, maximum: float)
signal defeated

const ENEMY_GROUP := &"enemies"
const NavigatorScript = preload("res://scripts/components/enemy_navigator.gd")
const LIGHTNING_COLORS := [Color("bfe8ff"), Color("4aa8ff")]
const LIGHTNING_SEGMENTS := 7
const LIGHTNING_WIDTH := 0.022
const LIGHTNING_CORE_WIDTH := 0.009

@export var lightning_enabled := true:
	set(value):
		lightning_enabled = value
		if is_node_ready():
			_light.visible = value
			if not value:
				_lightning_mesh.clear_surfaces()
@export_range(0.1, 20.0) var travel_speed := 4.0
@export_range(0.0, 8.0) var hover_height := 2.2
@export_range(0.0, 1.0) var bob_amplitude := 0.16
@export_range(0.0, 6.0) var bob_speed := 1.6
@export var max_health := 80.0
@export var health := 80.0
@export var aim_height := 0.0

var _player: AnimationPlayer
var _idle_clip := &""
var _flight_clip := &""
var _navigator: Node
var _defeated := false
var _bob_time := 0.0
var _lightning_tick := 0.0
var _lightning_mesh := ImmediateMesh.new()
var _rng := RandomNumberGenerator.new()
var _wing_points: Array[Vector3] = []
@onready var _light: OmniLight3D = $StormLight
@onready var _sparks: CPUParticles3D = $ElectricSparks

func _ready() -> void:
	_rng.randomize()
	max_health = maxf(max_health, 1.0)
	health = clampf(health, 0.0, max_health)
	add_to_group(ENEMY_GROUP)
	_setup_lightning()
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
	lightning_enabled = false
	_sparks.emitting = false
	if _player != null:
		_player.stop()
	remove_from_group(ENEMY_GROUP)
	defeated.emit()
	queue_free()

func _setup_lightning() -> void:
	_wing_points = [
		Vector3(-1.45, 1.10, 0.30),
		Vector3(1.45, 1.10, 0.30),
		Vector3(-0.85, 0.80, 0.05),
		Vector3(0.85, 0.80, 0.05),
		Vector3(0.0, 0.42, -0.78),
		Vector3(0.0, -0.35, 1.45),
	]
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "Lightning"
	mesh_instance.mesh = _lightning_mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	mesh_instance.material_override = material
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_instance.set_meta(&"selection_ignore", true)
	add_child(mesh_instance)
	_light.visible = lightning_enabled

func _setup_animation() -> void:
	_player = find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _player == null:
		return
	for clip in _player.get_animation_list():
		if clip.ends_with("Idle") or clip.ends_with("Flight"):
			_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		if clip.ends_with("Idle"):
			_idle_clip = clip
		elif clip.ends_with("Flight"):
			_flight_clip = clip
	if _idle_clip != &"":
		_player.play(_idle_clip)

func _setup_navigation() -> void:
	_navigator = get_node_or_null("Navigator")
	if _navigator == null:
		_navigator = NavigatorScript.new()
		_navigator.name = "Navigator"
		_navigator.flying = true
		_navigator.hover_height = hover_height
		_navigator.bob_amplitude = bob_amplitude
		_navigator.bob_speed = bob_speed
		add_child(_navigator)
	_navigator.state_changed.connect(_on_navigation_state_changed)

func _on_navigation_state_changed(_state: StringName) -> void:
	_sync_animation()

func _process(delta: float) -> void:
	_bob_time += delta * bob_speed
	_update_lightning(delta)

func _sync_animation() -> void:
	if _player == null:
		return
	var active: bool = _navigator != null and (_navigator.is_moving() or _navigator.is_attacking())
	var clip := _flight_clip if active else _idle_clip
	if clip != &"" and _player.current_animation != clip:
		_player.play(clip)

func _update_lightning(delta: float) -> void:
	if not lightning_enabled:
		return
	_lightning_tick -= delta
	_light.light_energy = 0.7 + sin(_bob_time * 3.0) * 0.18
	if _lightning_tick > 0.0:
		return
	_lightning_tick = _rng.randf_range(0.045, 0.085)
	_draw_lightning()

func _draw_lightning() -> void:
	_lightning_mesh.clear_surfaces()
	if _wing_points.is_empty():
		return
	var pairs := [
		[0, 2], [1, 3], [2, 4], [3, 5], [2, 3], [0, 1],
	]
	_lightning_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(2):
		var pair: Array = pairs[_rng.randi_range(0, pairs.size() - 1)]
		var start := _wing_points[pair[0]]
		var end := _wing_points[pair[1]]
		_draw_bolt(start, end)
	_lightning_mesh.surface_end()

func _draw_bolt(start: Vector3, end: Vector3) -> void:
	var direction := (end - start).normalized()
	var side := direction.cross(Vector3.UP).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	var up := direction.cross(side).normalized()
	var previous := start
	for i in range(1, LIGHTNING_SEGMENTS + 1):
		var point := start.lerp(end, i / float(LIGHTNING_SEGMENTS))
		if i < LIGHTNING_SEGMENTS:
			point += side * _rng.randf_range(-0.18, 0.18) + up * _rng.randf_range(-0.18, 0.18)
		for layer in range(LIGHTNING_COLORS.size()):
			_lightning_mesh.surface_set_color(LIGHTNING_COLORS[layer])
			for axis in [side, up]:
				var width: Vector3 = axis * (LIGHTNING_WIDTH if layer == 0 else LIGHTNING_CORE_WIDTH)
				for vertex in [previous - width, previous + width, point + width, previous - width, point + width, point - width]:
					_lightning_mesh.surface_add_vertex(vertex)
		previous = point
