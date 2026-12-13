extends Node3D
## World-space route ribbon and mesh-only echoes; never duplicates gameplay nodes.
var _track: Array[Dictionary] = []
var _age := 0.0
var _duration := 0.75
var _ribbon_material: StandardMaterial3D
var _echoes: Array[Node3D] = []
var _materials: Array[StandardMaterial3D] = []

func setup(unit: Node3D, track: Array[Dictionary]) -> void:
	_track = track.duplicate(true)
	_duration = maxf(0.01, (float(_track[-1].time) - float(_track[0].time)) / 4.0)
	_ribbon_material = _material(0.7)
	var mesh := ImmediateMesh.new()
	var vertices := 0
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, _track.size()):
		var a: Vector3 = _track[i - 1].position + Vector3.UP * 0.15
		var b: Vector3 = _track[i].position + Vector3.UP * 0.15
		var direction := b - a
		if direction.length_squared() < 0.00001:
			continue
		var side := direction.cross(Vector3.UP).normalized()
		if side.length_squared() < 0.01:
			side = Vector3.RIGHT
		for width in [0.16, 0.035]:
			var offset: Vector3 = side * float(width)
			for point in [a - offset, a + offset, b + offset, a - offset, b + offset, b - offset]:
				mesh.surface_add_vertex(point)
				vertices += 1
	if vertices > 0:
		mesh.surface_end()
		var ribbon := MeshInstance3D.new()
		ribbon.mesh = mesh
		ribbon.material_override = _ribbon_material
		ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ribbon)
	for i in 4:
		var echo := Node3D.new()
		add_child(echo)
		_echoes.append(echo)
		var material := _material(0.3)
		_materials.append(material)
		var count := 0
		for source in unit.find_children("*", "MeshInstance3D", true, false):
			if source.mesh == null or not source.is_visible_in_tree() or source.get_meta(&"selection_ignore", false):
				continue
			var copy := MeshInstance3D.new()
			copy.mesh = source.mesh
			copy.transform = unit.global_transform.affine_inverse() * source.global_transform
			copy.material_override = material
			copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			echo.add_child(copy)
			count += 1
			if count >= 48:
				break
		echo.basis = unit.global_basis
	_update_visuals()

func _material(alpha: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = Color(1.0, 0.15, 0.45, alpha)
	material.emission_enabled = true
	material.emission = Color(1, 0.05, 0.25)
	material.emission_energy_multiplier = 2.0
	return material

func _process(delta: float) -> void:
	_age += delta
	if _age >= _duration + 0.6:
		queue_free()
		return
	_update_visuals()

func _update_visuals() -> void:
	var fade := clampf(1.0 - maxf(0, _age - _duration) / 0.6, 0, 1)
	_ribbon_material.albedo_color.a = 0.7 * fade
	for i in _echoes.size():
		var elapsed := _age - i * 0.09
		_echoes[i].visible = elapsed >= 0
		var time := float(_track[-1].time) - maxf(0, elapsed) * 4.0
		_echoes[i].position = _point_at(time)
		_materials[i].albedo_color.a = 0.32 * fade * (1.0 - float(i) * 0.18)

func _point_at(time: float) -> Vector3:
	for i in range(1, _track.size()):
		if float(_track[i].time) >= time:
			var a: Dictionary = _track[i - 1]
			var b: Dictionary = _track[i]
			return (a.position as Vector3).lerp(b.position, clampf((time - float(a.time)) / maxf(0.00001, float(b.time) - float(a.time)), 0, 1))
	return _track[-1].position
