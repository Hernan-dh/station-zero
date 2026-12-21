extends MeshInstance3D
## Terrain-following center marker and the exact gameplay defense radius.
var _material := StandardMaterial3D.new()
func _ready() -> void:
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_meta(&"selection_ignore", true)
	top_level = true
	global_transform = Transform3D.IDENTITY
func show_at(point: Vector3, radius: float, navigation: Node, valid := true, preview := false) -> void:
	_material.albedo_color = Color(0.25, 1, 0.8, 0.8) if valid else Color(1, 0.2, 0.12, 0.85)
	if preview and valid:
		_material.albedo_color = Color(0.8, 0.5, 1, 0.85)
	var geometry := ImmediateMesh.new()
	geometry.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in [0.8, radius]:
		for i in 96:
			var corners: Array[Vector3] = []
			for pair in [Vector2(i, -0.06), Vector2(i, 0.06), Vector2(i + 1, 0.06), Vector2(i + 1, -0.06)]:
				var angle: float = pair.x * TAU / 96
				var vertex: Vector3 = point + Vector3(cos(angle), 0, sin(angle)) * (float(ring) + pair.y)
				vertex.y = float(navigation.height_at(vertex)) + 0.12
				corners.append(vertex)
			for index in [0, 1, 2, 0, 2, 3]:
				geometry.surface_add_vertex(corners[index])
	geometry.surface_end()
	mesh = geometry
	visible = true
