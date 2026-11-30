extends Node3D
## Allied reinforcement summoned by the Portal Gate. A short-lived aether
## construct that hunts the nearest hostile, fires arc bolts at it, and returns
## to its gate when the battlefield is clear.

const ENEMY_GROUP := &"enemies"
const ALLY_GROUP := &"allies"

@export var lifetime := 30.0
@export var move_speed := 7.0
@export var hover_height := 1.7
@export var attack_range := 10.0
@export var attack_damage := 16.0
@export var attack_interval := 0.8

var home_position := Vector3.ZERO
var _age := 0.0
var _attack_timer := 0.0
var _flash := 0.0
var _beam_mesh := ImmediateMesh.new()
var _beam_end := Vector3.ZERO
var _body: Node3D
var _ring: MeshInstance3D
var _light: OmniLight3D
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	add_to_group(ALLY_GROUP)
	if home_position == Vector3.ZERO:
		home_position = global_position
	_build_visual()
	set_process(true)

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
	_age += delta
	if _age >= lifetime:
		queue_free()
		return
	_attack_timer = maxf(0.0, _attack_timer - delta)
	_flash = maxf(0.0, _flash - delta)
	_animate(delta)
	var target := _nearest_enemy()
	if target != null:
		_pursue(target, delta)
	else:
		_return_home(delta)
	_draw_bolt()

func _nearest_enemy() -> Node3D:
	var nearest: Node3D
	var best := INF
	for node in get_tree().get_nodes_in_group(ENEMY_GROUP):
		if not node is Node3D or not is_instance_valid(node) or node.is_queued_for_deletion():
			continue
		if node.has_method("is_alive") and not bool(node.call("is_alive")):
			continue
		var point := _aim_point(node as Node3D)
		var distance := global_position.distance_squared_to(point)
		if distance < best:
			best = distance
			nearest = node as Node3D
	return nearest

func _pursue(target: Node3D, delta: float) -> void:
	var point := _aim_point(target)
	var offset := point - global_position
	var distance := offset.length()
	var flat := Vector3(offset.x, 0.0, offset.z)
	if flat.length_squared() > 0.0001:
		rotation.y = atan2(flat.x, flat.z)
	if distance > attack_range:
		var goal := point + Vector3.UP * hover_height
		global_position = global_position.move_toward(goal, move_speed * delta)
	elif distance < attack_range * 0.4:
		global_position = global_position.move_toward(point - offset.normalized() * attack_range * 0.5, move_speed * delta)
	if distance <= attack_range and _attack_timer <= 0.0:
		_attack_timer = attack_interval
		_flash = 0.16
		_beam_end = point
		if target.has_method("take_damage"):
			target.call("take_damage", attack_damage)

func _return_home(delta: float) -> void:
	var goal := home_position + Vector3.UP * hover_height
	global_position = global_position.move_toward(goal, move_speed * delta)
	if (goal - global_position).length_squared() > 0.0001:
		var flat := goal - global_position
		rotation.y = atan2(flat.x, flat.z)

func _aim_point(target: Node3D) -> Vector3:
	if target.has_method("get_aim_position"):
		return target.call("get_aim_position")
	return target.global_position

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
