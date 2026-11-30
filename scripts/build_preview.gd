extends Node3D
## Translucent construction preview. It owns only the ghost model, footprint
## slab and placement colours; placement validity comes from build_placement.gd.

const InterfaceStyle = preload("res://scripts/interface_style.gd")

var _model: Node3D
var _model_material: StandardMaterial3D
var _footprint: MeshInstance3D
var _footprint_material: StandardMaterial3D
var _footprint_mesh := BoxMesh.new()

func _init() -> void:
	top_level = true
	_model_material = StandardMaterial3D.new()
	_model_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_model_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_model_material.emission_enabled = true
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)
	_footprint_material = StandardMaterial3D.new()
	_footprint_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_footprint_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_footprint = MeshInstance3D.new()
	_footprint.name = "Footprint"
	_footprint.mesh = _footprint_mesh
	_footprint.material_override = _footprint_material
	_footprint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_footprint)
	visible = false
	_set_color(true)

func apply_blueprint(scene: PackedScene, footprint: Dictionary) -> void:
	var half: Vector2 = footprint.half
	var center: Vector2 = footprint.center
	var base_offset := float(footprint.base_offset)
	_footprint_mesh.size = Vector3(half.x * 2.0, 0.04, half.y * 2.0)
	_footprint.position = Vector3(center.x, -base_offset + 0.03, center.y)
	_rebuild_model(scene)
	_set_color(true)

func place_at(position: Vector3, ground: float, base_offset: float, yaw: float, valid: bool) -> void:
	global_position = Vector3(position.x, ground + base_offset if is_finite(ground) else position.y, position.z)
	rotation.y = yaw
	_set_color(valid)

func _rebuild_model(scene: PackedScene) -> void:
	for child in _model.get_children():
		_model.remove_child(child)
		child.free()
	var template := scene.instantiate()
	_clone_meshes(template, template, _model, Transform3D.IDENTITY, true)
	template.free()

func _clone_meshes(node: Node, root: Node, parent: Node3D, xform: Transform3D, shown: bool) -> void:
	var local := xform
	if node is Node3D and node != root:
		local = xform * (node as Node3D).transform
	if node is Node3D:
		shown = shown and (node as Node3D).visible
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and shown:
		var copy := MeshInstance3D.new()
		copy.name = node.name
		copy.mesh = (node as MeshInstance3D).mesh
		copy.transform = local
		copy.material_override = _model_material
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(copy)
	for child in node.get_children():
		_clone_meshes(child, root, parent, local, shown)

func _set_color(valid: bool) -> void:
	var color := InterfaceStyle.BUILD_PREVIEW_VALID if valid else InterfaceStyle.BUILD_PREVIEW_INVALID
	_model_material.albedo_color = Color(color, InterfaceStyle.BUILD_PREVIEW_MODEL_ALPHA)
	_model_material.emission = color * InterfaceStyle.BUILD_PREVIEW_EMISSION
	_footprint_material.albedo_color = Color(color, InterfaceStyle.BUILD_PREVIEW_FOOTPRINT_ALPHA)
