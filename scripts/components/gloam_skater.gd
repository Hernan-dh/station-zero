extends "res://scripts/components/combat_unit.gd"
## A hovering manta whose moving shadow conceals nearby friendly units.
const SHADE := &"borrowed_shade"
@export var shade_radius := 4.0
var _wings: Array[Node3D] = []
var _clock := 0.0
var _field: MeshInstance3D
var _shadow_tick := 0.0
var _shadow_center := Vector3.INF

func _init() -> void:
	ability_description = "Borrowed Shade: conceals friendly ground units inside its moving shadow."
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
	if not portrait_mode:
		add_to_group("gloam_skaters")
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
	var shadow := ShaderMaterial.new()
	shadow.shader = preload("res://resources/shaders/gloam_shadow.gdshader")
	_field.material_override = shadow
	_field.set_meta(&"selection_ignore", true)
	_field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_field)
	_field.top_level = true
	_field.global_transform = Transform3D.IDENTITY
	super._ready()

## Coverage is queried at target acquisition time, so there is no lingering
## status timer and no shared effect for overlapping Skaters to overwrite.
func covers_unit(unit: Node3D) -> bool:
	if _defeated or is_stunned() or unit == self or not Targeting.is_alive(unit):
		return false
	if "flying" in unit and bool(unit.get("flying")):
		return false
	if not Faction.are_friendly(faction, Targeting.faction_of(unit)):
		return false
	var offset := unit.global_position - global_position
	return Vector2(offset.x, offset.z).length() <= shade_radius

func _process(delta: float) -> void:
	_clock += delta
	for i in _wings.size():
		_wings[i].rotation.z = sin(_clock * 2.5) * 0.12 * (-1 if i == 0 else 1)
	_field.visible = not _defeated and not is_stunned()
	_shadow_tick -= delta
	var navigation: Node = _navigator.get("_navigation") if is_instance_valid(_navigator) else null
	if not is_instance_valid(navigation) or not navigation.is_initialized():
		_field.visible = false
		return
	if _field.visible and (_shadow_tick <= 0 or global_position.distance_squared_to(_shadow_center) > 0.01):
		_rebuild_shadow(navigation)
		_shadow_tick = 0.1

func _rebuild_shadow(navigation: Node) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# A polar grid follows the same circular footprint used for concealment.
	for ring in 8:
		for sector in 48:
			var corners: Array[Vector2] = []
			for corner in [Vector2(ring, sector), Vector2(ring + 1, sector), Vector2(ring + 1, sector + 1), Vector2(ring, sector + 1)]:
				var angle: float = corner.y * TAU / 48.0
				corners.append(Vector2(cos(angle), sin(angle)) * corner.x * shade_radius / 8.0)
			for index in [0, 1, 2, 0, 2, 3]:
				var offset: Vector2 = corners[index]
				var point := Vector3(global_position.x + offset.x, 0, global_position.z + offset.y)
				point.y = float(navigation.height_at(point)) + 0.08
				surface.set_uv(offset / (shade_radius * 2) + Vector2.ONE * 0.5)
				surface.add_vertex(point)
	_field.mesh = surface.commit()
	_shadow_center = global_position
