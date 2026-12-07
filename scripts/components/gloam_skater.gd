extends "res://scripts/components/combat_unit.gd"
## A hovering manta whose moving shadow conceals nearby friendly units.
const Status = preload("res://scripts/components/status_effect.gd")
const SHADE := &"borrowed_shade"
@export var shade_radius := 4.0
var _wings: Array[Node3D] = []
var _clock := 0.0
var _shade_timer := 0.0
var _effect: Resource
var _field: MeshInstance3D

func _init() -> void:
	max_health = 95.0
	health = 95.0
	travel_speed = 3.6
	flying = true
	aim_height = 0.0
	attack_range = 6.5
	attack_damage = 10.0
	attack_interval = 1.8
	auto_engage = true
	engagement_range = 12.0
	requires_line_of_sight = true

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.8
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

func _ready() -> void:
	_effect = Status.new()
	_effect.set("id", SHADE)
	_effect.set("duration", 0.6)
	var violet := _material(Color(0.34, 0.04, 0.7))
	var cyan := _material(Color(0.1, 0.85, 0.85))
	var body := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	body.mesh = sphere
	body.scale = Vector3(0.7, 0.3, 2.1)
	body.material_override = violet
	$Model.add_child(body)
	for side in [-1, 1]:
		var wing := MeshInstance3D.new()
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for vertex in [Vector3(0, 0, -0.7), Vector3(side * 2.4, 0.25, 0.2), Vector3(side * 1.5, 0, 1.3), Vector3(0, 0, -0.7), Vector3(side * 1.5, 0, 1.3), Vector3(0, 0, 0.8)]:
			surface.add_vertex(vertex)
		surface.generate_normals()
		wing.mesh = surface.commit()
		wing.material_override = violet
		$Model.add_child(wing)
		_wings.append(wing)
		for i in 5:
			var spot := MeshInstance3D.new()
			spot.mesh = sphere
			spot.scale = Vector3(0.22, 0.04, 0.35)
			spot.position = Vector3(side * (0.5 + i * 0.3), 0.12 + i * 0.025, 0.2 + i * 0.1)
			spot.material_override = cyan
			wing.add_child(spot)
	_field = MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = shade_radius
	disc.bottom_radius = shade_radius
	disc.height = 0.025
	_field.mesh = disc
	var shadow := _material(Color(0.3, 0.05, 0.65, 0.25))
	shadow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_field.material_override = shadow
	_field.set_meta(&"selection_ignore", true)
	_field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_field)
	super._ready()

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _defeated:
		return
	_shade_timer -= delta
	if _shade_timer <= 0.0:
		_shade_timer = 0.25
		if not is_stunned():
			for unit in get_tree().get_nodes_in_group("combat_units"):
				if unit == self or not Targeting.is_alive(unit) or Targeting.faction_of(unit) != faction:
					continue
				var offset: Vector3 = unit.global_position - global_position
				if Vector2(offset.x, offset.z).length() <= shade_radius and unit.global_position.y <= global_position.y:
					unit.add_status_effect(_effect, self)

func _process(delta: float) -> void:
	_clock += delta
	for i in _wings.size():
		_wings[i].rotation.z = sin(_clock * 2.5) * 0.12 * (-1 if i == 0 else 1)
	if is_instance_valid(_navigator) and is_instance_valid(_navigator.get("_navigation")):
		_field.global_position.y = _navigator.get("_navigation").height_at(global_position) + 0.08
	_field.visible = not _defeated and not is_stunned()
