extends "res://scripts/components/combat_unit.gd"
## Slow fungal artillery: armored crawler with a luminous spore canopy.
const BODY_SPHERE = preload("res://resources/meshes/cannoneer_sphere.tres")

var _legs: Array[Node3D] = []
var _clock := 0.0
var _recoil := 0.0
@onready var _model: Node3D = $Model
@onready var _spores: CPUParticles3D = $Spores

func _init() -> void:
	ability_description = "Spore Cannon: long-range spore bursts from a slow armored crawler."
	max_health = 150.0
	health = 150.0
	travel_speed = 2.0
	aim_height = 1.3
	attack_damage = 20.0
	attack_range = 10.0
	attack_interval = 2.8
	auto_engage = true
	engagement_range = 14.0
	requires_line_of_sight = true

func _ready() -> void:
	if portrait_mode:
		_build_body()
		return
	_build_body()
	attacked.connect(_on_attacked)
	super._ready()

func _material(color: Color, glow: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.75
	material.emission_enabled = glow > 0.0
	material.emission = color
	material.emission_energy_multiplier = glow
	return material

func _ellipsoid(parent: Node3D, position: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = BODY_SPHERE
	part.position = position
	part.scale = size
	part.material_override = material
	parent.add_child(part)
	return part

func _limb(parent: Node3D, start: Vector3, end: Vector3, width: float, material: Material) -> void:
	var segment := _ellipsoid(parent, (start + end) * 0.5, Vector3(width, start.distance_to(end), width), material)
	segment.quaternion = Quaternion(Vector3.UP, (end - start).normalized())

func _mushroom(position: Vector3, size: float, stem: Material, cap: Material, gills: Material) -> void:
	_limb(_model, position, position + Vector3.UP * size, size * 0.22, stem)
	var top := position + Vector3.UP * size
	_ellipsoid(_model, top, Vector3(size * 1.6, size * 0.22, size * 1.6), gills)
	_ellipsoid(_model, top + Vector3.UP * size * 0.15, Vector3(size * 1.7, size * 0.6, size * 1.7), cap)
	for i in 8:
		var angle := TAU * i / 8.0
		_ellipsoid(_model, top + Vector3(cos(angle) * size * 0.62, size * 0.3, sin(angle) * size * 0.62), Vector3.ONE * size * 0.12, gills)

func _build_body() -> void:
	var shell := _material(Color(0.28, 0.22, 0.25), 0.0)
	var stem := _material(Color(0.53, 0.34, 0.43), 0.0)
	var cap := _material(Color(0.38, 0.06, 0.62), 0.5)
	var gills := _material(Color(1.0, 0.36, 0.08), 1.8)
	_ellipsoid(_model, Vector3(0, 0.9, 0.2), Vector3(1.7, 1.1, 2.2), shell)
	_ellipsoid(_model, Vector3(0, 0.85, -1.05), Vector3(0.9, 0.65, 0.8), shell)
	for side in [-1, 1]:
		_ellipsoid(_model, Vector3(side * 0.28, 1.03, -1.37), Vector3(0.15, 0.1, 0.15), gills)
		for i in 3:
			var leg := Node3D.new()
			leg.position = Vector3(side * 0.65, 0.8, -0.7 + i * 0.65)
			_model.add_child(leg)
			_legs.append(leg)
			var knee := Vector3(side * 0.65, -0.1, -0.2)
			_limb(leg, Vector3.ZERO, knee, 0.25, shell)
			_limb(leg, knee, Vector3(side * 0.8, -0.78, -0.3), 0.16, shell)
	_mushroom(Vector3(0, 1.2, 0.35), 1.4, stem, cap, gills)
	_mushroom(Vector3(-0.65, 1.05, -0.45), 0.55, stem, cap, gills)
	_mushroom(Vector3(0.65, 1.05, 0.6), 0.65, stem, cap, gills)

func _process(delta: float) -> void:
	_clock += delta
	_recoil = maxf(0, _recoil - delta * 2.5)
	_model.rotation.x = _recoil * 0.12
	for i in _legs.size():
		_legs[i].rotation.x = sin(_clock * 5.0 + i * PI) * (0.18 if is_moving() else 0.02)

func _on_attacked(target: Node3D, _amount: float) -> void:
	_recoil = 1.0
	if is_instance_valid(target):
		var direction := to_local(Targeting.aim_point(target)) - _spores.position
		_spores.direction = direction.normalized()
	_spores.restart()
	_spores.emitting = true

func _on_unit_death() -> void:
	_spores.emitting = false
