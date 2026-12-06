extends "res://scripts/components/combat_unit.gd"
## A loose cloud of crystalline blades orbiting a volatile aether core.

var _shards: Array[Node3D] = []
var _elapsed := 0.0
var _flash := 0.0
@onready var _core_light: OmniLight3D = $CoreLight

func _init() -> void:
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
	_build_swarm()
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
