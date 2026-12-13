extends Node3D
## One shared world-space tether, retained long enough to unravel after death.
var _first: WeakRef
var _second: WeakRef
var _a := Vector3.ZERO
var _b := Vector3.ZERO
var _clock := 0.0
var _unravel := -1.0
var _mesh := ImmediateMesh.new()
var _material: StandardMaterial3D
var _pulses: Array[Dictionary] = []
var _sigil: MeshInstance3D

func setup(first: Node3D, second: Node3D) -> void:
	_first = weakref(first)
	_second = weakref(second)
	_a = first.global_position
	_b = second.global_position
	first.death_started.connect(unravel)
	second.death_started.connect(unravel)
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.albedo_color = Color(1, 0.08, 0.3, 0.85)
	_material.emission_enabled = true
	_material.emission = Color(1, 0.02, 0.18)
	_material.emission_energy_multiplier = 3.0
	var ribbon := MeshInstance3D.new()
	ribbon.mesh = _mesh
	ribbon.material_override = _material
	ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ribbon)
	_sigil = MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.18
	ring.outer_radius = 0.24
	_sigil.mesh = ring
	_sigil.material_override = _material
	_sigil.rotation.x = PI * 0.5
	add_child(_sigil)

func pulse(from: Node3D) -> void:
	if _unravel >= 0:
		return
	var spark := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.32
	spark.mesh = sphere
	spark.material_override = _material
	spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(spark)
	_pulses.append({"node": spark, "age": 0.0, "reverse": from == _second.get_ref()})
	spark.position = _b if from == _second.get_ref() else _a

func unravel(_source: Node = null) -> void:
	if _unravel < 0:
		_unravel = 0.0

func _point(t: float, strand := 0) -> Vector3:
	var sag := sin(t * PI)
	var amplitude := 0.10 + maxf(_unravel, 0) * 1.2
	return _a.lerp(_b, t) + Vector3(sin(t * TAU * 3 + _clock * 4 + strand * TAU / 3) * amplitude * sag, -0.45 * sag, cos(t * TAU * 3 + _clock * 4 + strand * TAU / 3) * amplitude * sag)

func _process(delta: float) -> void:
	_clock += delta
	var first: Node3D = _first.get_ref() as Node3D
	var second: Node3D = _second.get_ref() as Node3D
	if _unravel < 0:
		if not is_instance_valid(first) or not is_instance_valid(second):
			unravel()
		else:
			_a = first.global_position
			_b = second.global_position
	if _unravel >= 0:
		_unravel += delta
		_material.albedo_color.a = maxf(0, 1.0 - _unravel / 0.8)
		if _unravel >= 0.8:
			queue_free()
			return
	_sigil.position = _point(0.5)
	_sigil.rotate_y(delta * 2)
	_sigil.scale = Vector3.ONE * (1 + maxf(_unravel, 0) * 2)
	_mesh.clear_surfaces()
	if _a.distance_squared_to(_b) > 0.0001:
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for strand in 3:
			for i in 32:
				var t := float(i) / 32
				if _unravel > 0 and absf(t - 0.5) < _unravel * 0.5:
					continue
				var a := _point(t, strand)
				var b := _point(float(i + 1) / 32, strand)
				for axis in [Vector3.UP, Vector3.FORWARD]:
					var width: Vector3 = axis * 0.018
					for vertex in [a - width, a + width, b + width, a - width, b + width, b - width]:
						_mesh.surface_add_vertex(vertex)
		_mesh.surface_end()
	for i in range(_pulses.size() - 1, -1, -1):
		var entry := _pulses[i]
		entry.age = float(entry.age) + delta
		var t := minf(1, float(entry.age) / 0.4)
		entry.node.position = _point(1 - t if entry.reverse else t)
		entry.node.scale = Vector3.ONE * (1.0 - t * 0.7)
		if t >= 1:
			entry.node.queue_free()
			_pulses.remove_at(i)
