extends "res://scripts/components/combat_unit.gd"
## Cobra with a distance-sampled trail: body bends follow travel, not actor yaw.
const SPHERE = preload("res://resources/meshes/cannoneer_sphere.tres")
var _segments: Array[MeshInstance3D] = []
var _shapes: Array[CollisionShape3D] = []
var _trail: Array[Vector3] = []
var _distance := 0.0
var _coat_wait := 0.0
var _amber: StandardMaterial3D
var _initialized_body := false
@export var coat_recharge := 8.0

func _init() -> void:
	ability_description = "Brittle Coat: halves one incoming hit, then recharges over 8 seconds."
	max_health = 110.0
	health = 110.0
	travel_speed = 3.2
	aim_height = 1.1
	attack_damage = 18.0
	attack_range = 2.8
	attack_interval = 1.5
	auto_engage = true
	engagement_range = 8.0
	requires_line_of_sight = true

func _material(color: Color, glow: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.45
	material.roughness = 0.22
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = glow
	return material

func _part(parent: Node3D, size: Vector3, position: Vector3, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = SPHERE
	part.scale = size
	part.position = position
	part.material_override = material
	parent.add_child(part)
	return part

func _ready() -> void:
	_amber = _material(Color(1.0, 0.48, 0.04), 1.5)
	var ivory := _material(Color(0.85, 0.83, 0.7), 0.1)
	var dark := _material(Color(0.3, 0.34, 0.2), 0.1)
	_part($Model, Vector3(1.2, 1.35, 0.28), Vector3(0, 1.1, 0.1), _amber)
	_part($Model, Vector3(0.55, 0.5, 0.85), Vector3(0, 1.65, -0.25), ivory)
	for side in [-1, 1]:
		_part($Model, Vector3(0.12, 0.08, 0.15), Vector3(side * 0.23, 1.72, -0.55), _amber)
	for i in 22:
		var width := lerpf(0.5, 0.055, float(i) / 21)
		var segment := _part(self, Vector3(width, width, 0.34), Vector3.ZERO, ivory if i % 3 == 0 else dark)
		segment.top_level = true
		_segments.append(segment)
		var plate := _part(segment, Vector3(0.8, 0.2, 0.8), Vector3(0, 0.45, 0), _amber)
		plate.set_meta(&"selection_ignore", true)
		if not portrait_mode:
			var shape := CollisionShape3D.new()
			var sphere := SphereShape3D.new()
			sphere.radius = width * 0.5
			shape.shape = sphere
			$SelectionBody.add_child(shape)
			_shapes.append(shape)
	super._ready()

func take_damage(amount: float, source: Node = null) -> float:
	if _defeated or not is_finite(amount) or amount <= 0:
		return 0.0
	if _coat_wait <= 0:
		_coat_wait = coat_recharge
		return super.take_damage(amount * 0.5, source)
	return super.take_damage(amount, source)

func _process(delta: float) -> void:
	_coat_wait = maxf(0, _coat_wait - delta)
	_amber.emission_energy_multiplier = 1.5 if _coat_wait <= 0 else 0.2
	_update_body()

func _update_body() -> void:
	if not _initialized_body:
		for i in range(70, -1, -1):
			_trail.append(global_position + global_basis.z * float(i) * 0.08)
		_initialized_body = true
	var moved := global_position.distance_to(_trail[-1])
	if moved > 10.0:
		_initialized_body = false
		_trail.clear()
		_update_body()
		return
	if moved >= 0.04:
		_distance += moved
		_trail.append(global_position)
	while _trail.size() > 180:
		_trail.pop_front()
	var navigation: Node = _navigator.get("_navigation") if is_instance_valid(_navigator) else null
	for i in _segments.size():
		var remaining := (i + 1) * 0.22
		var point := _trail[0]
		var tangent := global_basis.z
		for j in range(_trail.size() - 1, 0, -1):
			var length := _trail[j].distance_to(_trail[j - 1])
			if remaining <= length and length > 0.0001:
				point = _trail[j].lerp(_trail[j - 1], remaining / length)
				tangent = (_trail[j - 1] - _trail[j]).normalized()
				break
			remaining -= length
		var side := tangent.cross(Vector3.UP).normalized()
		var candidate := point + side * sin(_distance * 3.0 - i * 0.55) * 0.12
		if is_instance_valid(navigation) and navigation.is_initialized():
			if navigation.is_walkable_at(candidate):
				point = candidate
			point.y = navigation.height_at(point)
		point.y += _segments[i].scale.y * 0.5
		_segments[i].global_position = point
		if tangent.length_squared() > 0.01:
			_segments[i].rotation.y = atan2(tangent.x, tangent.z)
		if i < _shapes.size():
			_shapes[i].global_position = point

func prepare_portrait() -> void:
	_update_body()
