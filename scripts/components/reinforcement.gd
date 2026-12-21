extends "res://scripts/components/combat_unit.gd"

const FactionScript = preload("res://scripts/components/combat_faction.gd")

@export var lifetime := 30.0
@export var move_speed := 7.0:
	set(value):
		move_speed = value
		travel_speed = value
@export_range(0.0, 8.0) var hover_height := 1.7

var home_position := Vector3.ZERO
var _age := 0.0
var _flash := 0.0
var _beam_mesh := ImmediateMesh.new()
var _beam_end := Vector3.ZERO
var _body: Node3D
var _ring: MeshInstance3D
var _light: OmniLight3D
var _rng := RandomNumberGenerator.new()

func _init() -> void:
	ability_description = "Aether Bolt: ranged energy attacks. Construct expires after 30 seconds."
	faction = FactionScript.ALLY
	max_health = 120.0
	health = 120.0
	travel_speed = 7.0
	flying = true
	aim_height = 1.2
	attack_range = 10.0
	attack_damage = 16.0
	attack_interval = 0.8
	requires_line_of_sight = true

func _ready() -> void:
	if portrait_mode:
		_build_visual()
		return
	_rng.randomize()
	travel_speed = move_speed
	if home_position == Vector3.ZERO:
		home_position = global_position
	_build_visual()
	super._ready()

func _build_visual() -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.62, 0.95, 1.0, 0.9)
	material.emission_enabled = true
	material.emission = Color(0.22, 0.78, 1.0)
	material.emission_energy_multiplier = 1.6

	_body = Node3D.new()
	_body.name = "Construct"
	add_child(_body)
	var shard := MeshInstance3D.new()
	shard.name = "Shard"
	var shard_mesh := SphereMesh.new()
	shard_mesh.radius = 0.45
	shard_mesh.height = 1.3
	shard_mesh.radial_segments = 4
	shard_mesh.rings = 2
	shard.mesh = shard_mesh
	shard.material_override = material
	shard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.add_child(shard)

	_ring = MeshInstance3D.new()
	_ring.name = "Ring"
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.68
	ring_mesh.outer_radius = 0.78
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 5
	_ring.mesh = ring_mesh
	var ring_material := material.duplicate() as StandardMaterial3D
	ring_material.albedo_color = Color(0.72, 0.55, 1.0, 0.85)
	ring_material.emission = Color(0.6, 0.35, 1.0)
	_ring.material_override = ring_material
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.add_child(_ring)

	_light = OmniLight3D.new()
	_light.name = "Glow"
	_light.light_color = Color(0.45, 0.8, 1.0)
	_light.light_energy = 0.7
	_light.omni_range = 4.0
	_body.add_child(_light)

	var beam := MeshInstance3D.new()
	beam.name = "Bolt"
	beam.mesh = _beam_mesh
	var beam_material := StandardMaterial3D.new()
	beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_material.vertex_color_use_as_albedo = true
	beam_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.material_override = beam_material
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.top_level = true
	add_child(beam)

func _process(delta: float) -> void:
	if not is_alive():
		return
	_age += delta
	if _age >= lifetime:
		die()
		return
	_flash = maxf(0.0, _flash - delta)
	_animate(delta)
	var target := _select_combat_target() if has_rally_point else Targeting.nearest_hostile(self, global_position)
	if target != null:
		_pursue(target, delta)
	else:
		_return_home(delta)
	_draw_bolt()

func _pursue(target: Node3D, delta: float) -> void:
	var point := Targeting.aim_point(target)
	var offset := point - global_position
	var distance := offset.length()
	var flat := Vector3(offset.x, 0.0, offset.z)
	if flat.length_squared() > 0.0001:
		rotation.y = atan2(flat.x, flat.z)
	var speed := get_effective_move_speed()
	if distance > attack_range:
		var goal := point + Vector3.UP * hover_height
		global_position = global_position.move_toward(goal, speed * delta)
	elif distance < attack_range * 0.4:
		global_position = global_position.move_toward(point - offset.normalized() * attack_range * 0.5, speed * delta)
	if try_attack(target):
		_flash = 0.16
		_beam_end = point

func _return_home(delta: float) -> void:
	var goal := (rally_point if has_rally_point else home_position) + Vector3.UP * hover_height
	global_position = global_position.move_toward(goal, get_effective_move_speed() * delta)
	if (goal - global_position).length_squared() > 0.0001:
		var flat := goal - global_position
		rotation.y = atan2(flat.x, flat.z)

func _nearest_enemy() -> Node3D:
	return Targeting.nearest_hostile(self, global_position)

func _aim_point(target: Node3D) -> Vector3:
	return Targeting.aim_point(target)

func _animate(delta: float) -> void:
	if _body != null:
		_body.rotation.y += delta * 2.4
		_body.position.y = sin(_age * 2.0) * 0.08
	if _ring != null:
		_ring.rotation.x += delta * 1.7
		_ring.rotation.z -= delta * 1.1

func _draw_bolt() -> void:
	_beam_mesh.clear_surfaces()
	if _flash <= 0.0:
		return
	var start := global_position
	var direction := (_beam_end - start)
	if direction.length_squared() < 0.0001:
		return
	var side := direction.normalized().cross(Vector3.UP).normalized() * 0.03
	var up := direction.normalized().cross(side).normalized() * 0.03
	_beam_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	_beam_mesh.surface_set_color(Color(0.55, 0.9, 1.0, _flash / 0.16))
	for axis in [side, up]:
		for vertex in [start - axis, start + axis, _beam_end + axis, start - axis, _beam_end + axis, _beam_end - axis]:
			_beam_mesh.surface_add_vertex(vertex)
	_beam_mesh.surface_end()
