extends CanvasLayer
## Picks metadata-tagged objects under selection_root and displays optional custom controls.

signal selection_changed(target: Node3D)

const InterfaceStyle = preload("res://scripts/interface_style.gd")
const Metadata = preload("res://scripts/metadata.gd")
const TEAL = InterfaceStyle.TEAL
const IVORY = InterfaceStyle.IVORY

@export var camera: Camera3D
@export var selection_root: Node3D
@export var picking_geometry: PackedScene

var _picking_prepared := false

var selected_object: Node3D
var selection_panel: PanelContainer
var selection_name: Label
var selection_material: StandardMaterial3D
var _info: VBoxContainer
var _object_controls: Dictionary = {}

func _ready() -> void:
	build_interface()
	get_viewport().size_changed.connect(_queue_panel_fit)
	selection_material = StandardMaterial3D.new()
	selection_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	selection_material.albedo_color = Color(TEAL, InterfaceStyle.SELECTION_OVERLAY_ALPHA)
	selection_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

func prepare_selection() -> void:
	if _picking_prepared or picking_geometry == null:
		return
	# Offline-baked bodies are already consolidated. Attach them to their original
	# branches so ancestry selection and animated parts keep working unchanged.
	var baked := picking_geometry.instantiate()
	for body in baked.get_children():
		var path := Metadata.attachment_path(body)
		if path.is_empty():
			continue
		var attachment := selection_root.get_node_or_null(path)
		if attachment == null:
			push_error("Stale picking bake: missing %s. Run scripts/tools/bake_picking.gd." % path)
			continue
		body.owner = null
		baked.remove_child(body)
		attachment.add_child(body)
	baked.free()
	_picking_prepared = true

func add_object_controls(target: Node3D, controls: Control, panel_top: float) -> void:
	_info.add_child(controls)
	_object_controls[target] = {"control": controls, "panel_top": panel_top}
	controls.visible = target == selected_object

func remove_object_controls(target: Node3D) -> void:
	if not _object_controls.has(target):
		return
	var entry: Dictionary = _object_controls[target]
	_object_controls.erase(target)
	var control: Control = entry.control
	if is_instance_valid(control):
		control.queue_free()
	if selected_object == target:
		set_selection(null)

func select_at(screen_position: Vector2) -> void:
	var origin := camera.project_ray_origin(screen_position)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + camera.project_ray_normal(screen_position) * camera.far)
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	var target: Node3D = null
	if not hit.is_empty():
		var node: Node = hit.collider
		while node != null and node != selection_root and selection_root.is_ancestor_of(node):
			if Metadata.has_display_name(node):
				target = node as Node3D
				break
			node = node.get_parent()
	set_selection(target)

func set_selection(target: Node3D) -> void:
	if target != null and not Metadata.has_display_name(target):
		push_error("Selectable node %s has no valid display_name metadata." % target.get_path())
		target = null
	if is_instance_valid(selected_object):
		for mesh in selected_object.find_children("*", "MeshInstance3D", true, false):
			mesh.material_overlay = null
	if is_instance_valid(selected_object) and selected_object.has_method("set_selection_display"):
		selected_object.set_selection_display(false)
	selected_object = target
	if is_instance_valid(target) and target.has_method("set_selection_display"):
		target.set_selection_display(true)
	selection_panel.visible = target != null
	selection_panel.offset_top = InterfaceStyle.SELECTION_TOP
	_info.custom_minimum_size.x = InterfaceStyle.CONTROL_WIDTH
	selection_panel.offset_right = InterfaceStyle.SELECTION_RIGHT
	selection_panel.size.x = InterfaceStyle.PANEL_WIDTH
	for object in _object_controls:
		var entry: Dictionary = _object_controls[object]
		entry.control.visible = object == target
		if object == target:
			selection_panel.offset_top = entry.panel_top
	if target != null:
		selection_name.text = Metadata.display_name(target)
		for mesh in target.find_children("*", "MeshInstance3D", true, false):
			if Metadata.selection_ignored(mesh):
				continue
			mesh.material_overlay = selection_material
	selection_changed.emit(target)
	_queue_panel_fit()

func build_interface() -> void:
	var ui := Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ui)
	selection_panel = PanelContainer.new()
	selection_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	selection_panel.offset_left = InterfaceStyle.SELECTION_LEFT
	selection_panel.offset_top = InterfaceStyle.SELECTION_TOP
	selection_panel.offset_right = InterfaceStyle.SELECTION_RIGHT
	selection_panel.offset_bottom = InterfaceStyle.SELECTION_BOTTOM
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = InterfaceStyle.PANEL_BG
	panel_style.border_color = TEAL
	panel_style.set_border_width_all(InterfaceStyle.SELECTION_BORDER_WIDTH)
	panel_style.content_margin_left = InterfaceStyle.PANEL_PADDING
	panel_style.content_margin_right = InterfaceStyle.PANEL_PADDING
	panel_style.content_margin_top = InterfaceStyle.SELECTION_CONTENT_MARGIN
	panel_style.content_margin_bottom = InterfaceStyle.SELECTION_CONTENT_MARGIN
	selection_panel.add_theme_stylebox_override("panel", panel_style)
	ui.add_child(selection_panel)
	_info = VBoxContainer.new()
	_info.custom_minimum_size.x = InterfaceStyle.CONTROL_WIDTH
	_info.add_theme_constant_override("separation", InterfaceStyle.SELECTION_SEPARATION)
	selection_panel.add_child(_info)
	InterfaceStyle.label(_info, "SELECTED OBJECT", InterfaceStyle.FONT_CAPTION, TEAL, Vector2.ZERO)
	selection_name = InterfaceStyle.label(_info, "", InterfaceStyle.FONT_NAME, IVORY, Vector2.ZERO)
	selection_panel.hide()

func _queue_panel_fit() -> void:
	call_deferred("_fit_selected_panel")

func _fit_selected_panel() -> void:
	if not is_instance_valid(selected_object) or not _object_controls.has(selected_object):
		return
	var controls: Control = _object_controls[selected_object].control
	if not controls.has_method("fit_available_height"):
		return
	var viewport_size := get_viewport().get_visible_rect().size
	if controls.has_method("preferred_panel_width"):
		var width: float = controls.preferred_panel_width(viewport_size.x - InterfaceStyle.SELECTION_LEFT - 20.0)
		_info.custom_minimum_size.x = width - InterfaceStyle.PANEL_PADDING * 2
		selection_panel.offset_right = InterfaceStyle.SELECTION_LEFT + width
		selection_panel.size.x = width
	var height := viewport_size.y
	# Preserve the footer clearance and the selection heading/panel padding.
	var heading := _info.get_combined_minimum_size().y - controls.get_combined_minimum_size().y + InterfaceStyle.SELECTION_CONTENT_MARGIN * 2
	controls.fit_available_height(height + InterfaceStyle.SELECTION_BOTTOM - 20.0 - heading)
	selection_panel.offset_top = 20.0 - height
	selection_panel.offset_bottom = InterfaceStyle.SELECTION_BOTTOM
	selection_panel.size.y = height + InterfaceStyle.SELECTION_BOTTOM - 20.0
