extends "res://scripts/components/combat_unit.gd"
## A loose cloud of crystalline blades orbiting a volatile aether core.

const AbilityScript = preload("res://scripts/components/unit_ability.gd")
const FRAGMENT_ABILITY := &"crystalline_volley"

@export_range(1, 14) var fragments_per_volley := 3
@export_range(0.1, 30.0) var fragment_regen_time := 5.0
@export_range(0.1, 30.0) var fragment_interval := 3.5
@export_range(0.1, 30.0) var fragment_range := 9.0
@export_range(0.1, 100.0) var fragment_damage := 8.0
@export_range(1.0, 100.0) var fragment_speed := 18.0

var _fragment_ability: Resource
var _shards: Array[Node3D] = []
var _regeneration: Array[float] = []
var _projectiles: Array[Dictionary] = []
var _elapsed := 0.0
var _flash := 0.0
@onready var _core_light: OmniLight3D = $CoreLight

func _init() -> void:
	ability_description = "Crystalline Volley: launches three orbiting fragments; spent fragments regenerate."
	max_health = 75.0
	health = 75.0
	travel_speed = 4.5
	flying = true
	aim_height = 0.0
	attack_damage = 9.0
	attack_range = 3.5
	attack_interval = 0.8
	auto_engage = true
	engagement_range = 10.0

func _ready() -> void:
	if portrait_mode:
		_build_swarm()
		return
	_build_swarm()
	_fragment_ability = AbilityScript.new()
	_fragment_ability.set("id", FRAGMENT_ABILITY)
	_fragment_ability.set("display_name", "Crystalline Volley")
	_fragment_ability.set("cooldown", fragment_interval)
	_fragment_ability.set("range", fragment_range)
	abilities.append(_fragment_ability)
	attacked.connect(_on_attacked)
	super._ready()

func _material(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.45
	material.roughness = 0.25
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	return material

func _build_swarm() -> void:
	var violet := _material(Color(0.48, 0.06, 0.8), 1.1)
	var cyan := _material(Color(0.12, 0.8, 1.0), 1.8)
	var core_material := _material(Color(1.0, 0.18, 0.95), 3.0)
	var core := MeshInstance3D.new()
	var core_mesh := SphereMesh.new()
	core_mesh.radius = 0.24
	core_mesh.height = 0.48
	core.mesh = core_mesh
	core.material_override = core_material
	$Model.add_child(core)
	# Each crystal has two sharp tips and contrasting luminous facets.
	var crystal := _crystal_mesh()
	for i in 14:
		var pivot := Node3D.new()
		$Model.add_child(pivot)
		_shards.append(pivot)
		_regeneration.append(0.0)
		var blade := MeshInstance3D.new()
		blade.mesh = crystal
		blade.set_surface_override_material(0, violet)
		blade.set_surface_override_material(1, cyan)
		blade.scale = Vector3(0.85 + 0.12 * (i % 3), 0.7 + 0.18 * (i % 4), 0.85)
		blade.rotation.z = PI * 0.5
		pivot.add_child(blade)

func _crystal_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var ring := [Vector3(0.16, 0.0, 0.0), Vector3(0.0, 0.0, 0.10),
		Vector3(-0.16, 0.0, 0.0), Vector3(0.0, 0.0, -0.10)]
	for facet in 2:
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in 4:
			if i % 2 != facet:
				continue
			var a: Vector3 = ring[i]
			var b: Vector3 = ring[(i + 1) % 4]
			for vertex in [Vector3(0, 0.55, 0), b, a, Vector3(0, -0.55, 0), a, b]:
				surface.add_vertex(vertex)
		surface.generate_normals()
		surface.commit(mesh)
	return mesh

## A volley consumes orbiting fragments. Each one reforms independently, even
## when the swarm has no target or is stunned.
func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _defeated:
		return
	_regenerate_fragments(delta)
	_advance_fragments(delta)
	_fragment_ability.set("cooldown", fragment_interval)
	_fragment_ability.set("range", fragment_range)
	if not ability_ready(FRAGMENT_ABILITY) or get_available_fragments() == 0:
		return
	var target := Targeting.nearest_hostile(self, get_aim_position(), fragment_range, true, true)
	if target != null:
		use_ability(FRAGMENT_ABILITY, target)

func use_ability(reference: Variant, target: Node3D = null) -> bool:
	var index := _ability_index(reference)
	var is_volley := index >= 0 and abilities[index] == _fragment_ability
	if not is_volley:
		return super.use_ability(reference, target)
	if target == null or not is_instance_valid(target) or get_available_fragments() == 0:
		return false
	if not Targeting.is_alive(target) or not Targeting.is_hostile(self, target):
		return false
	if not target.has_method("take_damage") or not Targeting.has_line_of_sight(self, target):
		return false
	if not super.use_ability(reference, target):
		return false
	_launch_fragments(target)
	return true

func get_available_fragments() -> int:
	var count := 0
	for remaining in _regeneration:
		if remaining <= 0.0:
			count += 1
	return count

func _launch_fragments(target: Node3D) -> void:
	var launched := 0
	for i in _shards.size():
		if _regeneration[i] > 0.0:
			continue
		var shard := _shards[i]
		var fragment := shard.get_child(0).duplicate() as MeshInstance3D
		add_child(fragment)
		fragment.top_level = true
		fragment.global_transform = (shard.get_child(0) as Node3D).global_transform
		fragment.set_meta(&"selection_ignore", true)
		_projectiles.append({"mesh": fragment, "target": weakref(target), "damage": fragment_damage, "lifetime": 3.0})
		shard.visible = false
		_regeneration[i] = maxf(fragment_regen_time, 0.01)
		launched += 1
		if launched >= fragments_per_volley:
			break
	_flash = 1.0

func _regenerate_fragments(delta: float) -> void:
	for i in _regeneration.size():
		if _regeneration[i] <= 0.0:
			continue
		_regeneration[i] = maxf(0.0, _regeneration[i] - delta)
		if _regeneration[i] <= 0.0:
			_shards[i].visible = true

func _advance_fragments(delta: float) -> void:
	for i in range(_projectiles.size() - 1, -1, -1):
		var entry := _projectiles[i]
		var fragment := entry["mesh"] as MeshInstance3D
		var target := (entry["target"] as WeakRef).get_ref() as Node3D
		entry["lifetime"] = float(entry["lifetime"]) - delta
		if float(entry["lifetime"]) <= 0.0 or not is_instance_valid(target) or not Targeting.is_alive(target) or not Targeting.is_hostile(self, target):
			fragment.queue_free()
			_projectiles.remove_at(i)
			continue
		var destination := Targeting.aim_point(target)
		var next := fragment.global_position.move_toward(destination, fragment_speed * delta)
		var query := PhysicsRayQueryParameters3D.create(fragment.global_position, next, 1)
		query.exclude = Targeting._sight_exclusions(self, target)
		query.hit_from_inside = true
		if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			fragment.queue_free()
			_projectiles.remove_at(i)
			continue
		var distance := fragment.global_position.distance_to(destination)
		if distance <= fragment_speed * delta:
			deal_damage_to(target, float(entry["damage"]))
			fragment.queue_free()
			_projectiles.remove_at(i)
		else:
			fragment.global_position = next
			fragment.rotate_object_local(Vector3.UP, delta * 10.0)

func _on_unit_death() -> void:
	for entry in _projectiles:
		var fragment := entry["mesh"] as MeshInstance3D
		if is_instance_valid(fragment):
			fragment.queue_free()
	_projectiles.clear()

func _process(delta: float) -> void:
	_elapsed += delta
	_flash = maxf(0.0, _flash - delta * 3.0)
	_core_light.light_energy = 1.1 + 0.3 * sin(_elapsed * 4.0) + _flash * 1.5
	for i in _shards.size():
		var angle := TAU * float(i) / float(_shards.size()) + _elapsed * (0.8 if i % 2 == 0 else -0.6)
		var radius := 0.65 + 0.18 * float(i % 4) + _flash * 0.16
		var shard := _shards[i]
		shard.position = Vector3(cos(angle) * radius, sin(angle * 1.7 + i) * 0.45, sin(angle) * radius)
		shard.rotation = Vector3(0.3 * sin(_elapsed + i), -angle, 0.3 * cos(_elapsed * 1.3 + i))

func _on_attacked(_target: Node3D, _amount: float) -> void:
	_flash = 1.0

func prepare_portrait() -> void:
	_process(0.0)
