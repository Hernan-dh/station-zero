extends "res://scripts/components/combat_unit.gd"
## Shared Wound splits one hit once; each recipient applies its own mitigation.
var _partner: WeakRef
var _wings: Array[Node3D] = []
var _clock := 0.0
var _link: MeshInstance3D

func _init() -> void:
	max_health = 100.0
	health = 100.0
	flying = true
	travel_speed = 3.2
	aim_height = 0.0
	attack_damage = 12.0
	attack_range = 7.0
	attack_interval = 1.8
	auto_engage = true
	engagement_range = 12.0
	requires_line_of_sight = true

func pair_with(other: Node3D) -> void:
	if other == self or not is_instance_valid(other):
		return
	_partner = weakref(other)
	other._partner = weakref(self)

func take_damage(amount: float, source: Node = null) -> float:
	if _defeated or not is_finite(amount) or amount <= 0:
		return 0.0
	var other: Node3D = _partner.get_ref() as Node3D if _partner != null else null
	if is_instance_valid(other) and other.is_alive():
		var own := _receive_share(amount * 0.5, source)
		return own + other._receive_share(amount * 0.5, source)
	return super.take_damage(amount, source)

func _receive_share(amount: float, source: Node) -> float:
	return super.take_damage(amount, source)

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 1.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

func _ready() -> void:
	var ivory := _material(Color(0.9, 0.72, 0.58))
	var red := _material(Color(0.85, 0.04, 0.22))
	var body := MeshInstance3D.new()
	var crystal := PrismMesh.new()
	crystal.size = Vector3(0.45, 1.8, 0.5)
	body.mesh = crystal
	body.material_override = ivory
	$Model.add_child(body)
	for side in [-1, 1]:
		var wing := MeshInstance3D.new()
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for vertex in [Vector3(0, 0.7, 0), Vector3(side * 1.5, 1.1, 0.1), Vector3(side * 0.8, -0.8, 0.3), Vector3(0, 0.7, 0), Vector3(side * 0.8, -0.8, 0.3), Vector3(0, -0.4, 0)]:
			surface.add_vertex(vertex)
		surface.generate_normals()
		wing.mesh = surface.commit()
		wing.material_override = red
		$Model.add_child(wing)
		_wings.append(wing)
	_link = MeshInstance3D.new()
	var line := CylinderMesh.new()
	line.top_radius = 0.025
	line.bottom_radius = 0.025
	line.height = 1
	_link.mesh = line
	_link.material_override = red
	_link.top_level = true
	_link.set_meta(&"selection_ignore", true)
	add_child(_link)
	super._ready()

func _process(delta: float) -> void:
	_clock += delta
	for i in _wings.size():
		_wings[i].rotation.z = sin(_clock * 3) * 0.1 * (-1 if i == 0 else 1)
	var other: Node3D = _partner.get_ref() as Node3D if _partner != null else null
	_link.visible = not _defeated and is_instance_valid(other) and other.is_alive()
	if _link.visible:
		var offset: Vector3 = other.global_position - global_position
		_link.global_position = (global_position + other.global_position) * 0.5
		_link.scale = Vector3(1, maxf(offset.length(), 0.001), 1)
		if offset.length_squared() > 0.0001:
			_link.quaternion = Quaternion(Vector3.UP, offset.normalized())
