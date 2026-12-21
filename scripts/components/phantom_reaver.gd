extends "res://scripts/components/combat_unit.gd"
## A swift spectral predator that tears into nearby defenders.

const AbilityScript = preload("res://scripts/components/unit_ability.gd")
const StatusScript = preload("res://scripts/components/status_effect.gd")
const PHASE_ID := &"spectral_phase"
@export_range(0.1, 30.0) var phase_duration := 3.0
@export_range(0.1, 60.0) var phase_cooldown := 9.0
@export_range(0.0, 1.0) var phase_damage_multiplier := 0.35
var _phase_ability: Resource
var _phase_effect: Resource
var _phase_blend := 0.0
var _phase_materials: Array[Dictionary] = []
var _legs: Array[Node3D] = []
var _clock := 0.0
var _strike := 0.0
@onready var _model: Node3D = $Model
@onready var _trail: CPUParticles3D = $PhaseTrail

func _init() -> void:
	ability_description = "Spectral Phase: reduces incoming damage by 65% for 3 seconds."
	max_health = 85.0
	health = 85.0
	travel_speed = 4.8
	aim_height = 1.0
	attack_damage = 16.0
	attack_range = 2.8
	attack_interval = 1.0
	auto_engage = true
	engagement_range = 8.0
	requires_line_of_sight = true

func _ready() -> void:
	if portrait_mode:
		_build_body()
		return
	_build_body()
	_phase_effect = StatusScript.new()
	_phase_effect.set("id", PHASE_ID)
	_phase_effect.set("duration", phase_duration)
	_phase_effect.set("damage_taken_multiplier", phase_damage_multiplier)
	_phase_ability = AbilityScript.new()
	_phase_ability.set("id", PHASE_ID)
	_phase_ability.set("display_name", "Spectral Phase")
	_phase_ability.set("requires_target", false)
	_phase_ability.set("cooldown", phase_cooldown)
	_phase_ability.set("self_status_effect", _phase_effect)
	abilities.append(_phase_ability)
	attacked.connect(_on_attacked)
	super._ready()

func _material(color: Color, glow: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	material.metallic = 0.3
	material.roughness = 0.35
	material.emission_enabled = true
	material.emission = Color(color.r, color.g, color.b)
	material.emission_energy_multiplier = glow
	_phase_materials.append({"material": material, "color": color, "glow": glow})
	return material

func _ellipsoid(parent: Node3D, position: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var shape := SphereMesh.new()
	shape.radius = 0.5
	shape.height = 1.0
	part.mesh = shape
	part.position = position
	part.scale = size
	part.material_override = material
	parent.add_child(part)
	return part

func _limb(parent: Node3D, start: Vector3, end: Vector3, width: float, material: Material) -> void:
	var segment := _ellipsoid(parent, (start + end) * 0.5, Vector3(width, start.distance_to(end), width), material)
	segment.quaternion = Quaternion(Vector3.UP, (end - start).normalized())

func _build_body() -> void:
	var hide := _material(Color(0.26, 0.13, 0.48, 0.68), 0.35)
	var armor := _material(Color(0.22, 0.12, 0.38, 0.92), 0.25)
	var glow := _material(Color(0.72, 0.28, 1.0, 1.0), 2.0)
	_ellipsoid(_model, Vector3(0, 1.25, 0.25), Vector3(0.9, 0.9, 1.65), hide)
	_ellipsoid(_model, Vector3(0, 1.55, -0.55), Vector3(1.05, 0.75, 0.85), armor)
	_ellipsoid(_model, Vector3(0, 1.55, -1.06), Vector3(0.6, 0.55, 0.8), armor)
	_ellipsoid(_model, Vector3(0, 1.3, -1.43), Vector3(0.48, 0.22, 0.45), hide)
	for side in [-1, 1]:
		_ellipsoid(_model, Vector3(side * 0.25, 1.66, -1.34), Vector3(0.12, 0.08, 0.16), glow)
		_limb(_model, Vector3(side * 0.3, 1.75, -0.4), Vector3(side * 0.75, 2.18, 0.15), 0.13, armor)
		for front in [true, false]:
			var leg := Node3D.new()
			leg.position = Vector3(side * 0.45, 1.15, -0.55 if front else 0.75)
			_model.add_child(leg)
			_legs.append(leg)
			var knee := Vector3(side * 0.22, -0.5, -0.15 if front else 0.3)
			var foot := Vector3(side * 0.28, -1.03, -0.45 if front else 0.05)
			_limb(leg, Vector3.ZERO, knee, 0.28, hide)
			_limb(leg, knee, foot, 0.17, hide)
			for claw in 3:
				_limb(leg, foot + Vector3((claw - 1) * 0.12, 0, 0), foot + Vector3((claw - 1) * 0.14, -0.03, -0.24), 0.055, glow)
	_limb(_model, Vector3(0, 1.4, 0.85), Vector3(0, 1.9, 1.65), 0.17, hide)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _defeated:
		return
	_phase_effect.set("duration", phase_duration)
	_phase_effect.set("damage_taken_multiplier", phase_damage_multiplier)
	_phase_ability.set("cooldown", phase_cooldown)
	if get_combat_target() != null and ability_ready(PHASE_ID):
		use_ability(PHASE_ID)

func _process(delta: float) -> void:
	_clock += delta
	_strike = maxf(0.0, _strike - delta * 4.0)
	var moving: bool = _navigator != null and bool(_navigator.is_moving())
	var phased := has_status_effect(PHASE_ID) and not _defeated
	_phase_blend = move_toward(_phase_blend, 1.0 if phased else 0.0, delta * 5.0)
	for entry in _phase_materials:
		var material := entry["material"] as StandardMaterial3D
		var base: Color = entry["color"]
		material.albedo_color = base.lerp(Color(0.55, 0.65, 1.0, 0.18), _phase_blend)
		material.emission_energy_multiplier = float(entry["glow"]) + _phase_blend * (1.2 + sin(_clock * 12.0) * 0.3)
	_trail.emitting = (moving or phased) and not _defeated
	for i in _legs.size():
		_legs[i].rotation.x = sin(_clock * 9.0 + (PI if i == 0 or i == 3 else 0.0)) * (0.35 if moving else 0.025)
	_model.position.z = -_strike * 0.22

func _on_attacked(_target: Node3D, _amount: float) -> void:
	_strike = 1.0

func _on_unit_death() -> void:
	_trail.emitting = false
