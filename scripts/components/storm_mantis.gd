extends "res://scripts/components/combat_unit.gd"

const FactionScript = preload("res://scripts/components/combat_faction.gd")
const NavigatorScript = preload("res://scripts/components/enemy_navigator.gd")
const AbilityScript = preload("res://scripts/components/unit_ability.gd")
const TargetQuery = preload("res://scripts/components/combat_targeting.gd")

const CHAIN_ABILITY_ID := &"chain_lightning"
const LIGHTNING_COLORS := [Color("bfe8ff"), Color("4aa8ff")]
const LIGHTNING_SEGMENTS := 7
const LIGHTNING_WIDTH := 0.022
const LIGHTNING_CORE_WIDTH := 0.009
const DISCHARGE_SEGMENTS := 8
const DISCHARGE_WIDTH := 0.030
const DISCHARGE_CORE_WIDTH := 0.013
const DISCHARGE_JITTER := 0.16
const DISCHARGE_FLASH_TIME := 0.32

@export var lightning_enabled := true:
	set(value):
		lightning_enabled = value
		if is_node_ready():
			_light.visible = value
			if not value:
				_lightning_mesh.clear_surfaces()
				_discharge_mesh.clear_surfaces()
				_discharge_arcs.clear()
@export_range(0.0, 8.0) var hover_height := 2.2
@export_range(0.0, 1.0) var bob_amplitude := 0.16
@export_range(0.0, 6.0) var bob_speed := 1.6
@export_range(0.0, 20.0) var chain_range := 9.0
@export_range(0.0, 15.0) var chain_radius := 5.0
@export_range(1, 8) var chain_targets := 4
@export_range(0.0, 100.0) var chain_damage := 10.0
@export_range(0.5, 30.0) var chain_interval := 6.5
@export_range(0.0, 1.0) var chain_damage_falloff := 0.8

var _chain_ability: Resource
var _bob_time := 0.0
var _lightning_tick := 0.0
var _lightning_mesh := ImmediateMesh.new()
var _discharge_mesh := ImmediateMesh.new()
var _discharge_arcs: Array[Dictionary] = []
var _discharge_index := 0
var _discharge_flash := 0.0
var _casting_chain := false
var _rng := RandomNumberGenerator.new()
var _wing_points: Array[Vector3] = []
var _claw_points: Array[Vector3] = [
	Vector3(-0.34, 0.18, -1.10),
	Vector3(0.34, 0.18, -1.10),
]
@onready var _light: OmniLight3D = $StormLight
@onready var _sparks: CPUParticles3D = $ElectricSparks

func _init() -> void:
	ability_description = "Chain Lightning: jumps between nearby hostile units and structures."
	faction = FactionScript.ENEMY
	max_health = 90.0
	health = 90.0
	travel_speed = 4.2
	flying = true
	aim_height = 0.0
	attack_damage = 14.0
	attack_interval = 1.8
	attack_range = 7.5
	auto_engage = true
	engagement_range = 12.0
	requires_line_of_sight = true

func _ready() -> void:
	if portrait_mode:
		return
	_rng.randomize()
	_setup_lightning()
	_configure_chain_ability()
	if _chain_ability != null and not abilities.has(_chain_ability):
		abilities.append(_chain_ability)
	_setup_navigation()
	if not attacked.is_connected(_on_attacked):
		attacked.connect(_on_attacked)
	super._ready()

func _setup_lightning() -> void:
	_wing_points = [
		Vector3(-1.45, 1.10, 0.30),
		Vector3(1.45, 1.10, 0.30),
		Vector3(-0.85, 0.80, 0.05),
		Vector3(0.85, 0.80, 0.05),
		Vector3(0.0, 0.42, -0.78),
		Vector3(0.0, -0.35, 1.45),
	]
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "Lightning"
	mesh_instance.mesh = _lightning_mesh
	mesh_instance.material_override = material
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_instance.set_meta(&"selection_ignore", true)
	add_child(mesh_instance)

	var discharge := MeshInstance3D.new()
	discharge.name = "Discharge"
	discharge.mesh = _discharge_mesh
	discharge.material_override = material.duplicate()
	discharge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	discharge.set_meta(&"selection_ignore", true)
	discharge.top_level = true
	add_child(discharge)
	_light.visible = lightning_enabled

func _configure_chain_ability() -> void:
	_chain_ability = AbilityScript.new()
	_chain_ability.set("id", CHAIN_ABILITY_ID)
	_chain_ability.set("display_name", "Chain Lightning")
	_chain_ability.set("cooldown", chain_interval)
	_chain_ability.set("range", chain_range)
	_chain_ability.set("damage", chain_damage)
	_chain_ability.set("requires_target", false)
	_chain_ability.set("affects_structures", true)
	_chain_ability.set("chain_count", chain_targets)
	_chain_ability.set("chain_radius", chain_radius)
	_chain_ability.set("chain_damage_falloff", chain_damage_falloff)

func _setup_navigation() -> void:
	var navigator := get_node_or_null("Navigator")
	if navigator == null:
		navigator = NavigatorScript.new()
		navigator.name = "Navigator"
		add_child(navigator)
	navigator.set("flying", true)
	navigator.set("hover_height", hover_height)
	navigator.set("bob_amplitude", bob_amplitude)
	navigator.set("bob_speed", bob_speed)

func _animation_clip_aliases() -> Dictionary:
	return {"movement": ["Flight"]}

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _defeated or _chain_ability == null:
		return
	_chain_ability.set("cooldown", chain_interval)
	_chain_ability.set("range", chain_range)
	_chain_ability.set("damage", chain_damage)
	_chain_ability.set("chain_count", chain_targets)
	_chain_ability.set("chain_radius", chain_radius)
	_chain_ability.set("chain_damage_falloff", chain_damage_falloff)
	if not ability_ready(CHAIN_ABILITY_ID):
		return
	var target := _find_chain_target()
	if target == null:
		return
	_casting_chain = true
	var used := use_ability(CHAIN_ABILITY_ID, target)
	_casting_chain = false
	if used:
		_spawn_chain_visual(_chain_ability.get("last_targets"))

func _find_chain_target() -> Node3D:
	var origin := get_aim_position()
	var nearest: Node3D
	var best := chain_range * chain_range
	for candidate in TargetQuery.hostile_targets_in_radius(self, origin, chain_range, true):
		if not candidate.has_method("take_damage"):
			continue
		var distance := origin.distance_squared_to(TargetQuery.aim_point(candidate))
		if distance <= best:
			best = distance
			nearest = candidate
	return nearest

func _on_unit_death() -> void:
	lightning_enabled = false
	_sparks.emitting = false
	_discharge_arcs.clear()
	_discharge_mesh.clear_surfaces()

func _process(delta: float) -> void:
	_bob_time += delta * bob_speed
	_discharge_flash = maxf(0.0, _discharge_flash - delta)
	_update_lightning(delta)
	_update_discharge(delta)

func _update_lightning(delta: float) -> void:
	if not lightning_enabled:
		return
	_lightning_tick -= delta
	var flash := _discharge_flash / DISCHARGE_FLASH_TIME
	_light.light_energy = 0.7 + sin(_bob_time * 3.0) * 0.18 + flash * 1.8
	if _lightning_tick > 0.0:
		return
	_lightning_tick = _rng.randf_range(0.045, 0.085)
	_draw_lightning()

func _draw_lightning() -> void:
	_lightning_mesh.clear_surfaces()
	if _wing_points.is_empty():
		return
	var pairs := [
		[0, 2], [1, 3], [2, 4], [3, 5], [2, 3], [0, 1],
	]
	_lightning_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(2):
		var pair: Array = pairs[_rng.randi_range(0, pairs.size() - 1)]
		var start := _wing_points[pair[0]]
		var end := _wing_points[pair[1]]
		_draw_bolt(start, end)
	_lightning_mesh.surface_end()

func _draw_bolt(start: Vector3, end: Vector3) -> void:
	var direction := (end - start).normalized()
	var side := direction.cross(Vector3.UP).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	var up := direction.cross(side).normalized()
	var previous := start
	for i in range(1, LIGHTNING_SEGMENTS + 1):
		var point := start.lerp(end, i / float(LIGHTNING_SEGMENTS))
		if i < LIGHTNING_SEGMENTS:
			point += side * _rng.randf_range(-0.18, 0.18) + up * _rng.randf_range(-0.18, 0.18)
		for layer in range(LIGHTNING_COLORS.size()):
			_lightning_mesh.surface_set_color(LIGHTNING_COLORS[layer])
			for axis in [side, up]:
				var width: Vector3 = axis * (LIGHTNING_WIDTH if layer == 0 else LIGHTNING_CORE_WIDTH)
				for vertex in [previous - width, previous + width, point + width, previous - width, point + width, point - width]:
					_lightning_mesh.surface_add_vertex(vertex)
		previous = point

func _on_attacked(target: Node3D, _amount: float) -> void:
	if _casting_chain or not lightning_enabled or target == null or not is_instance_valid(target):
		return
	_flash_discharge()
	_spawn_arc(null, target, 0.26)

func _spawn_chain_visual(targets: Array) -> void:
	if not lightning_enabled or targets.is_empty():
		return
	_flash_discharge()
	for index in targets.size():
		var from_node: Node3D = null if index == 0 else targets[index - 1] as Node3D
		_spawn_arc(from_node, targets[index] as Node3D, 0.38)

func _flash_discharge() -> void:
	_discharge_flash = DISCHARGE_FLASH_TIME

func _spawn_arc(from_node: Node3D, to_node: Node3D, lifetime: float) -> void:
	if to_node == null or not is_instance_valid(to_node):
		return
	if _discharge_arcs.size() >= 12:
		_discharge_arcs.pop_front()
	_discharge_arcs.append({
		"from_node": from_node,
		"to_node": to_node,
		"from_point": _claw_point() if from_node == null else _effect_point(from_node),
		"to_point": _effect_point(to_node),
		"ttl": lifetime,
		"max_ttl": lifetime,
	})

func _claw_point() -> Vector3:
	var point := _claw_points[_discharge_index % _claw_points.size()]
	_discharge_index += 1
	return to_global(point)

func _effect_point(node: Node3D) -> Vector3:
	if node == self:
		return _claw_point()
	if node.has_method("get_aim_position"):
		return node.get_aim_position()
	return node.global_position + Vector3.UP * 1.0

func _update_discharge(delta: float) -> void:
	for index in range(_discharge_arcs.size() - 1, -1, -1):
		var arc := _discharge_arcs[index]
		arc["ttl"] = float(arc["ttl"]) - delta
		if float(arc["ttl"]) <= 0.0:
			_discharge_arcs.remove_at(index)
	_draw_discharge()

func _draw_discharge() -> void:
	_discharge_mesh.clear_surfaces()
	if _discharge_arcs.is_empty():
		return
	_discharge_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for arc in _discharge_arcs:
		var start: Vector3 = arc["from_point"]
		var end: Vector3 = arc["to_point"]
		var from_node = arc["from_node"]
		var to_node = arc["to_node"]
		if from_node is Node3D and is_instance_valid(from_node):
			start = _effect_point(from_node)
		if to_node is Node3D and is_instance_valid(to_node):
			end = _effect_point(to_node)
		if start.distance_squared_to(end) < 0.0001:
			continue
		var alpha := clampf(float(arc["ttl"]) / maxf(float(arc["max_ttl"]), 0.001), 0.0, 1.0)
		_draw_discharge_bolt(start, end, alpha)
	_discharge_mesh.surface_end()

func _draw_discharge_bolt(start: Vector3, end: Vector3, alpha: float) -> void:
	var direction := (end - start).normalized()
	var side := direction.cross(Vector3.UP).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	var up := direction.cross(side).normalized()
	var previous := start
	for i in range(1, DISCHARGE_SEGMENTS + 1):
		var point := start.lerp(end, i / float(DISCHARGE_SEGMENTS))
		if i < DISCHARGE_SEGMENTS:
			point += side * _rng.randf_range(-DISCHARGE_JITTER, DISCHARGE_JITTER)
			point += up * _rng.randf_range(-DISCHARGE_JITTER, DISCHARGE_JITTER)
		for layer in range(LIGHTNING_COLORS.size()):
			var color: Color = LIGHTNING_COLORS[layer]
			color.a = alpha
			_discharge_mesh.surface_set_color(color)
			for axis in [side, up]:
				var width: Vector3 = axis * (DISCHARGE_WIDTH if layer == 0 else DISCHARGE_CORE_WIDTH)
				for vertex in [previous - width, previous + width, point + width, previous - width, point + width, point - width]:
					_discharge_mesh.surface_add_vertex(vertex)
		previous = point
