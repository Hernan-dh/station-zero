extends PanelContainer
## Blueprint picker for runtime construction. Shows material costs and whether
## each structure draws or generates power, and provides manual rotation,
## placement feedback and demolition controls.

const InterfaceStyle = preload("res://scripts/interface_style.gd")
const BuildCatalog = preload("res://scripts/build_catalog.gd")

const PANEL_TOP := 266.0
const PANEL_HEIGHT := 556.0
const LIST_HEIGHT := 300.0

var _economy: Node
var _build_manager: Node
var _buttons: Dictionary = {}
var _detail: Label
var _rotate_left: Button
var _rotate_right: Button
var _demolish: Button
var _cancel: Button
var _feedback := ""
var _feedback_valid := true

func bind(economy: Node, build_manager: Node) -> void:
	_economy = economy
	_build_manager = build_manager
	_build()
	build_manager.blueprint_changed.connect(_on_blueprint_changed)
	build_manager.demolition_changed.connect(_on_demolition_changed)
	build_manager.placement_feedback.connect(_on_placement_feedback)
	economy.changed.connect(_sync)
	_sync()

func _build() -> void:
	custom_minimum_size = Vector2(InterfaceStyle.PANEL_WIDTH, 0)
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -38.0 - InterfaceStyle.PANEL_WIDTH
	offset_right = -38.0
	offset_top = PANEL_TOP
	offset_bottom = PANEL_TOP + PANEL_HEIGHT
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", InterfaceStyle.panel_style(InterfaceStyle.ACCENT))

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	add_child(box)
	InterfaceStyle.label(box, "CONSTRUCTION", InterfaceStyle.FONT_CAPTION, InterfaceStyle.ACCENT, Vector2.ZERO)
	InterfaceStyle.label(box, "SELECT A BLUEPRINT, THEN CLICK TERRAIN", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	var list := ScrollContainer.new()
	list.custom_minimum_size = Vector2(0, LIST_HEIGHT)
	list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(list)
	var buttons := VBoxContainer.new()
	buttons.custom_minimum_size = Vector2(InterfaceStyle.CONTROL_WIDTH, 0)
	buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_theme_constant_override("separation", 5)
	list.add_child(buttons)
	for blueprint in _build_manager.call("get_blueprints"):
		var origin: Button = InterfaceStyle.button(buttons, _button_text(blueprint))
		origin.tooltip_text = _tooltip(blueprint)
		origin.pressed.connect(_select.bind(str(blueprint.id)))
		_buttons[str(blueprint.id)] = origin
	_detail = InterfaceStyle.label(box, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.custom_minimum_size = Vector2(InterfaceStyle.CONTROL_WIDTH, 0)
	var rotate_row := HBoxContainer.new()
	rotate_row.add_theme_constant_override("separation", 5)
	box.add_child(rotate_row)
	_rotate_left = InterfaceStyle.button(rotate_row, "Q  ROTATE LEFT")
	_rotate_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rotate_left.tooltip_text = "Rotate the preview 15 degrees counter-clockwise"
	_rotate_left.pressed.connect(_rotate_left_pressed)
	_rotate_right = InterfaceStyle.button(rotate_row, "ROTATE RIGHT  E")
	_rotate_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rotate_right.tooltip_text = "Rotate the preview 15 degrees clockwise"
	_rotate_right.pressed.connect(_rotate_right_pressed)
	_demolish = InterfaceStyle.button(box, "DEMOLISH STRUCTURE  X", true)
	_demolish.tooltip_text = "Demolish a constructed structure for a 50% material refund"
	_demolish.toggled.connect(_demolish_toggled)
	_cancel = InterfaceStyle.button(box, "CANCEL PLACEMENT")
	_cancel.pressed.connect(_cancel_placement)
	_sync()

func _select(blueprint_id: String) -> void:
	_build_manager.call("select_blueprint", blueprint_id)

func _cancel_placement() -> void:
	_build_manager.call("cancel_placement")

func _rotate_left_pressed() -> void:
	_build_manager.call("rotate_left")

func _rotate_right_pressed() -> void:
	_build_manager.call("rotate_right")

func _demolish_toggled(pressed: bool) -> void:
	if pressed:
		_build_manager.call("start_demolition")
	else:
		_build_manager.call("cancel_demolition")

func _on_blueprint_changed(blueprint_id: String) -> void:
	_feedback = ""
	_feedback_valid = true
	if blueprint_id.is_empty():
		_detail.text = ""
	else:
		var blueprint: Dictionary = _build_manager.call("get_blueprint", blueprint_id)
		_detail.text = BuildCatalog.describe(blueprint)
	_sync()

func _on_demolition_changed(active: bool) -> void:
	_detail.text = "CLICK A CONSTRUCTED STRUCTURE TO RECOVER MATERIALS" if active else _base_detail()
	_sync()

func _on_placement_feedback(message: String, valid: bool) -> void:
	_feedback = message
	_feedback_valid = valid
	_refresh_detail()

func _refresh_detail() -> void:
	var base := _base_detail()
	if _feedback.is_empty():
		_detail.text = base
	elif base.is_empty():
		_detail.text = _feedback
	else:
		_detail.text = "%s\n%s" % [base, _feedback]

func _base_detail() -> String:
	var active := str(_build_manager.call("active_blueprint_id")) if _build_manager != null else ""
	if active.is_empty():
		return ""
	var blueprint: Dictionary = _build_manager.call("get_blueprint", active)
	return BuildCatalog.describe(blueprint)

func _sync() -> void:
	if _build_manager == null or _economy == null:
		return
	var active := str(_build_manager.call("active_blueprint_id"))
	var demolishing: bool = bool(_build_manager.call("is_demolishing"))
	for blueprint in _build_manager.call("get_blueprints"):
		var id := str(blueprint.id)
		var button: Button = _buttons.get(id)
		if button == null:
			continue
		var affordable: bool = bool(_economy.call("can_afford", blueprint.cost))
		button.disabled = not affordable
		button.text = ("▶ " if id == active else "") + _button_text(blueprint)
	_rotate_left.disabled = active.is_empty()
	_rotate_right.disabled = active.is_empty()
	_demolish.set_pressed_no_signal(demolishing)
	_demolish.text = "EXIT DEMOLITION MODE" if demolishing else "DEMOLISH STRUCTURE  X"
	_cancel.disabled = active.is_empty()
	if demolishing or not _feedback.is_empty():
		_refresh_detail()

func _button_text(blueprint: Dictionary) -> String:
	var power := ""
	var draw := float(blueprint.energy_use)
	var generate := float(blueprint.energy_generation)
	if draw > 0.0:
		power = "   -%d PWR" % roundi(draw)
	elif generate > 0.0:
		power = "   +%d PWR" % roundi(generate)
	return "%s   %d MAT%s" % [str(blueprint.name).to_upper(), int(blueprint.cost), power]

func _tooltip(blueprint: Dictionary) -> String:
	return "%s  ·  %d materials\n%s" % [str(blueprint.name), int(blueprint.cost), BuildCatalog.describe(blueprint)]
