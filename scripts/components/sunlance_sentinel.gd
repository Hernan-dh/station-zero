extends "res://scripts/components/combat_unit.gd"
## Heavy hovering Sunlance Sentinel.
##
## Its primary attack is a long golden beam. Solar Judgement calls a column of
## light down on the densest group of hostiles, damaging units and structures.
## The shared combat base owns health, factions, targeting and animation timing.

const FactionScript = preload("res://scripts/components/combat_faction.gd")
const NavigatorScript = preload("res://scripts/components/enemy_navigator.gd")
const AbilityScript = preload("res://scripts/components/unit_ability.gd")
const TargetQuery = preload("res://scripts/components/combat_targeting.gd")

const JUDGEMENT_ABILITY_ID := &"solar_judgement"
const BEAM_COLORS := [Color(1.0, 0.58, 0.10, 1.0), Color(1.0, 0.93, 0.66, 1.0)]
const BEAM_WIDTH := 0.055
const BEAM_CORE_WIDTH := 0.018
const BEAM_SEGMENTS := 6
const JUDGEMENT_SEGMENTS := 28
const JUDGEMENT_FLASH_TIME := 0.55

@export var beam_enabled := true:
	set(value):
		beam_enabled = value
		if is_node_ready():
			if not value:
				_beam_arcs.clear()
				_judgement_flashes.clear()
				_beam_mesh.clear_surfaces()
				_judgement_mesh.clear_surfaces()
			_ember.emitting = value
@export_range(0.0, 8.0) var hover_height := 1.75
@export_range(0.0, 1.0) var bob_amplitude := 0.12
@export_range(0.0, 6.0) var bob_speed := 1.3
@export_range(0.0, 20.0) var judgement_range := 13.0
@export_range(0.0, 15.0) var judgement_radius := 4.0
@export_range(0.0, 120.0) var judgement_damage := 30.0
@export_range(0.5, 40.0) var judgement_interval := 10.0

var _judgement_ability: Resource
var _bob_time := 0.0
var _casting_ability := false
var _beam_mesh := ImmediateMesh.new()
var _judgement_mesh := ImmediateMesh.new()
var _beam_arcs: Array[Dictionary] = []
var _judgement_flashes: Array[Dictionary] = []
var _core_energy := 1.0

@onready var _core_light: OmniLight3D = $SolarCoreLight
@onready var _halo_light: OmniLight3D = $HaloLight
@onready var _ember: CPUParticles3D = $EmberMotes

func _init() -> void:
	ability_description = "Solar Judgement: a damaging column of light strikes clustered hostiles."
	faction = FactionScript.ENEMY
	max_health = 240.0
	health = 240.0
	travel_speed = 3.0
	flying = true
	aim_height = 0.55
	attack_damage = 30.0
	attack_interval = 2.2
	attack_range = 11.0
	auto_engage = true
	engagement_range = 16.0
	requires_line_of_sight = true

func _ready() -> void:
	if portrait_mode:
		return
	_setup_visuals()
	_configure_judgement()
	if _judgement_ability != null and not abilities.has(_judgement_ability):
		abilities.append(_judgement_ability)
	_setup_navigation()
	if not attacked.is_connected(_on_attacked):
		attacked.connect(_on_attacked)
	super._ready()

func _setup_visuals() -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true

	var beam := MeshInstance3D.new()
	beam.name = "SunBeam"
	beam.mesh = _beam_mesh
	beam.material_override = material
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.top_level = true
	beam.set_meta(&"selection_ignore", true)
	add_child(beam)

	var judgement := MeshInstance3D.new()
	judgement.name = "Judgement"
	judgement.mesh = _judgement_mesh
	judgement.material_override = material.duplicate()
	judgement.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	judgement.top_level = true
	judgement.set_meta(&"selection_ignore", true)
	add_child(judgement)

	_core_light.visible = beam_enabled
	_halo_light.visible = beam_enabled
	_ember.emitting = beam_enabled

func _configure_judgement() -> void:
	_judgement_ability = AbilityScript.new()
	_judgement_ability.set("id", JUDGEMENT_ABILITY_ID)
	_judgement_ability.set("display_name", "Solar Judgement")
	_judgement_ability.set("cooldown", judgement_interval)
	_judgement_ability.set("range", judgement_range)
	_judgement_ability.set("radius", judgement_radius)
	_judgement_ability.set("damage", judgement_damage)
	_judgement_ability.set("requires_target", false)
	_judgement_ability.set("affects_structures", true)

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
	navigator.set("separation_radius", 2.0)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _defeated or _judgement_ability == null:
		return
	_judgement_ability.set("cooldown", judgement_interval)
	_judgement_ability.set("range", judgement_range)
	_judgement_ability.set("radius", judgement_radius)
	_judgement_ability.set("damage", judgement_damage)
	if not ability_ready(JUDGEMENT_ABILITY_ID):
		return
	var target := _find_judgement_target()
	if target == null:
		return
	_casting_ability = true
	var used := use_ability(JUDGEMENT_ABILITY_ID, target)
	_casting_ability = false
	if used:
		_spawn_judgement_visual(target)

func _find_judgement_target() -> Node3D:
	var origin := get_aim_position()
	var nearest: Node3D
	var best := judgement_range * judgement_range
	for candidate in TargetQuery.hostile_targets_in_radius(
			self, origin, judgement_range, true, requires_line_of_sight):
		if not candidate.has_method("take_damage"):
			continue
		var distance := origin.distance_squared_to(TargetQuery.aim_point(candidate))
		if distance <= best:
			best = distance
			nearest = candidate
	return nearest

func _on_attacked(target: Node3D, _amount: float) -> void:
	if _casting_ability or not beam_enabled or target == null or not is_instance_valid(target):
		return
	_spawn_beam(TargetQuery.aim_point(target), 0.2)
	_core_energy = 1.8

func _spawn_beam(end: Vector3, lifetime: float) -> void:
	_beam_arcs.append({
		"start": _core_point(),
		"end": end,
		"ttl": lifetime,
		"max_ttl": lifetime,
	})
	if _beam_arcs.size() > 8:
		_beam_arcs.pop_front()

func _spawn_judgement_visual(target: Node3D) -> void:
	if not beam_enabled or target == null or not is_instance_valid(target):
		return
	var point := TargetQuery.aim_point(target)
	point.y = maxf(point.y, 0.05)
	_judgement_flashes.append({
		"point": point,
		"ttl": JUDGEMENT_FLASH_TIME,
		"max_ttl": JUDGEMENT_FLASH_TIME,
	})
	if _judgement_flashes.size() > 4:
		_judgement_flashes.pop_front()
	_core_energy = 2.4

func _core_point() -> Vector3:
	return to_global(Vector3(0.0, 0.72, -0.42))

func _process(delta: float) -> void:
	if not beam_enabled:
		return
	_bob_time += delta * bob_speed
	_core_energy = move_toward(_core_energy, 1.0, delta * 4.0)
	if _core_light != null:
		_core_light.light_energy = _core_energy + sin(_bob_time * 2.4) * 0.14
	if _halo_light != null:
		_halo_light.light_energy = 0.75 + sin(_bob_time * 1.7 + 0.8) * 0.12
	_update_beams(delta)
	_update_judgements(delta)

func _update_beams(delta: float) -> void:
	for index in range(_beam_arcs.size() - 1, -1, -1):
		var arc := _beam_arcs[index]
		arc["ttl"] = float(arc["ttl"]) - delta
		if float(arc["ttl"]) <= 0.0:
			_beam_arcs.remove_at(index)
	_beam_mesh.clear_surfaces()
	if _beam_arcs.is_empty():
		return
	_beam_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for arc in _beam_arcs:
		var alpha := clampf(float(arc["ttl"]) / maxf(float(arc["max_ttl"]), 0.001), 0.0, 1.0)
		_draw_beam(arc["start"], arc["end"], alpha)
	_beam_mesh.surface_end()

func _draw_beam(start: Vector3, end: Vector3, alpha: float) -> void:
	var direction := end - start
	if direction.length_squared() < 0.0001:
		return
	direction = direction.normalized()
	var camera := get_viewport().get_camera_3d()
	var to_camera := Vector3.UP
	if camera != null:
		to_camera = camera.global_position - start
	var side := direction.cross(to_camera).normalized()
	if side.length_squared() < 0.0001:
		side = direction.cross(Vector3.RIGHT).normalized()
	var up := direction.cross(side).normalized()
	for layer in range(BEAM_COLORS.size()):
		var color: Color = BEAM_COLORS[layer]
		color.a = alpha
		_beam_mesh.surface_set_color(color)
		var width := BEAM_WIDTH if layer == 0 else BEAM_CORE_WIDTH
		for axis in [side, up]:
			var offset: Vector3 = axis * width
			for vertex in [start - offset, start + offset, end + offset,
					start - offset, end + offset, end - offset]:
				_beam_mesh.surface_add_vertex(vertex)

func _update_judgements(delta: float) -> void:
	for index in range(_judgement_flashes.size() - 1, -1, -1):
		var flash := _judgement_flashes[index]
		flash["ttl"] = float(flash["ttl"]) - delta
		if float(flash["ttl"]) <= 0.0:
			_judgement_flashes.remove_at(index)
	_judgement_mesh.clear_surfaces()
	if _judgement_flashes.is_empty():
		return
	_judgement_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for flash in _judgement_flashes:
		var alpha := clampf(float(flash["ttl"]) / maxf(float(flash["max_ttl"]), 0.001), 0.0, 1.0)
		_draw_judgement(flash["point"], alpha)
	_judgement_mesh.surface_end()

func _draw_judgement(center: Vector3, alpha: float) -> void:
	var progress := 1.0 - alpha
	var ring_radius := judgement_radius * (0.35 + progress * 0.75)
	_judgement_mesh.surface_set_color(Color(1.0, 0.62, 0.12, alpha * 0.8))
	for i in range(JUDGEMENT_SEGMENTS):
		var a0 := TAU * i / JUDGEMENT_SEGMENTS
		var a1 := TAU * (i + 1) / JUDGEMENT_SEGMENTS
		var inner := ring_radius * 0.82
		var p0 := center + Vector3(cos(a0) * inner, 0.04, sin(a0) * inner)
		var p1 := center + Vector3(cos(a1) * inner, 0.04, sin(a1) * inner)
		var q0 := center + Vector3(cos(a0) * ring_radius, 0.04, sin(a0) * ring_radius)
		var q1 := center + Vector3(cos(a1) * ring_radius, 0.04, sin(a1) * ring_radius)
		_judgement_mesh.surface_add_vertex(p0)
		_judgement_mesh.surface_add_vertex(q0)
		_judgement_mesh.surface_add_vertex(q1)
		_judgement_mesh.surface_add_vertex(p0)
		_judgement_mesh.surface_add_vertex(q1)
		_judgement_mesh.surface_add_vertex(p1)
	# Crossed vertical planes form a visible pillar from any camera angle.
	var top := center + Vector3(0.0, 8.0, 0.0)
	var bottom := center + Vector3(0.0, 0.05, 0.0)
	var width := 0.85 * alpha + 0.12
	_judgement_mesh.surface_set_color(Color(1.0, 0.86, 0.48, alpha * 0.55))
	for plane in 2:
		var a := plane * PI * 0.5
		var axis := Vector3(cos(a), 0.0, sin(a)) * width
		for vertex in [bottom - axis, bottom + axis, top + axis,
				bottom - axis, top + axis, top - axis]:
			_judgement_mesh.surface_add_vertex(vertex)

func _animation_clip_aliases() -> Dictionary:
	return {"movement": ["Flight"]}

func _on_unit_death() -> void:
	beam_enabled = false
