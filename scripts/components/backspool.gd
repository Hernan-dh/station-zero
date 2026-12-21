extends "res://scripts/components/combat_unit.gd"
## Walking chronal reel. Recall Track reverses a mobile defender's real route.
const Ability = preload("res://scripts/components/unit_ability.gd")
const RECALL := &"recall_track"
@export var recall_range := 12.0
@export var recall_interval := 9.0
var _reels: Array[Node3D] = []
var _flash := 0.0
var _ability: Resource

func _init() -> void:
	ability_description = "Recall Track: rewinds a mobile hostile along its last 3 seconds of movement."
	max_health = 120.0
	health = 120.0
	travel_speed = 2.8
	aim_height = 1.4
	attack_range = 7.0
	attack_damage = 12.0
	attack_interval = 2.0
	auto_engage = true
	engagement_range = 14.0
	requires_line_of_sight = true

func _ready() -> void:
	if portrait_mode:
		_build_model()
		return
	_build_model()
	_ability = Ability.new()
	_ability.id = RECALL
	_ability.display_name = "Recall Track"
	_ability.cooldown = recall_interval
	_ability.range = recall_range
	abilities.append(_ability)
	super._ready()

func _part(mesh: Mesh, position: Vector3, color: Color) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = position
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.5
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.5
	part.material_override = material
	$Model.add_child(part)
	return part

func _build_model() -> void:
	for side in [-1, 1]:
		var ring := TorusMesh.new()
		ring.inner_radius = 0.75
		ring.outer_radius = 0.94
		var reel := _part(ring, Vector3(side * 0.38, 1.6, 0), Color(0.75, 0.62, 0.35))
		reel.rotation.z = PI * 0.5
		_reels.append(reel)
		var leg := BoxMesh.new()
		leg.size = Vector3(0.16, 1.3, 0.2)
		_part(leg, Vector3(side * 0.65, 0.65, 0), Color(0.2, 0.6, 0.6)).rotation.z = side * 0.25
		var foot := BoxMesh.new()
		foot.size = Vector3(0.35, 0.15, 0.65)
		_part(foot, Vector3(side * 0.8, 0.08, -0.15), Color(0.8, 0.75, 0.65))
	var core := CylinderMesh.new()
	core.top_radius = 0.48
	core.bottom_radius = 0.48
	core.height = 0.9
	_part(core, Vector3(0, 1.6, 0), Color(0.8, 0.05, 0.22)).rotation.z = PI * 0.5

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _defeated or not ability_ready(RECALL):
		return
	for target in Targeting.hostiles_in_radius(self, global_position, recall_range, false, true):
		var history := target.get_node_or_null("MovementHistory")
		if history != null and history.can_rewind() and not target.has_status_effect(&"borrowed_shade"):
			use_ability(RECALL, target)
			break

func use_ability(reference: Variant, target: Node3D = null) -> bool:
	if _ability_index(reference) != abilities.find(_ability):
		return super.use_ability(reference, target)
	if not is_instance_valid(target) or not Targeting.is_hostile(self, target) or not Targeting.is_alive(target):
		return false
	var history := target.get_node_or_null("MovementHistory")
	if history == null or not history.can_rewind() or not Targeting.has_line_of_sight(self, target):
		return false
	if not super.use_ability(reference, target):
		return false
	history.rewind()
	_flash = 0.8
	return true

func _process(delta: float) -> void:
	_flash = maxf(0, _flash - delta)
	for reel in _reels:
		reel.rotate_object_local(Vector3.UP, delta * (-12.0 if _flash > 0 else 1.5))
