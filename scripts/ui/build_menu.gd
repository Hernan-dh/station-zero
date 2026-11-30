extends PanelContainer
## Blueprint picker for runtime construction. Shows material costs and whether
## each structure draws or generates power.

const InterfaceStyle = preload("res://scripts/interface_style.gd")

const PANEL_TOP := 266.0

var _economy: Node
var _build_manager: Node
var _buttons: Dictionary = {}
var _detail: Label
var _cancel: Button

func bind(economy: Node, build_manager: Node) -> void:
	_economy = economy
	_build_manager = build_manager
	_build()
	build_manager.blueprint_changed.connect(_on_blueprint_changed)
	economy.changed.connect(_sync)
	_sync()

func _build() -> void:
	custom_minimum_size = Vector2(InterfaceStyle.PANEL_WIDTH, 0)
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -38.0 - InterfaceStyle.PANEL_WIDTH
	offset_right = -38.0
	offset_top = PANEL_TOP
	offset_bottom = PANEL_TOP + 326.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", InterfaceStyle.panel_style(InterfaceStyle.ACCENT))

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	add_child(box)
	InterfaceStyle.label(box, "CONSTRUCTION", InterfaceStyle.FONT_CAPTION, InterfaceStyle.ACCENT, Vector2.ZERO)
	InterfaceStyle.label(box, "SELECT A BLUEPRINT, THEN CLICK TERRAIN", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	for blueprint in _build_manager.call("get_blueprints"):
		var origin: Button = InterfaceStyle.button(box, _button_text(blueprint))
		origin.tooltip_text = _tooltip(blueprint)
		origin.pressed.connect(_select.bind(str(blueprint.id)))
		_buttons[str(blueprint.id)] = origin
	_detail = InterfaceStyle.label(box, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	_cancel = InterfaceStyle.button(box, "CANCEL PLACEMENT")
	_cancel.pressed.connect(_cancel_placement)
	_sync()

func _select(blueprint_id: String) -> void:
	_build_manager.call("select_blueprint", blueprint_id)

func _cancel_placement() -> void:
	_build_manager.call("cancel_placement")

func _on_blueprint_changed(blueprint_id: String) -> void:
	if blueprint_id.is_empty():
		_detail.text = ""
	else:
		var blueprint: Dictionary = _build_manager.call("get_blueprint", blueprint_id)
		_detail.text = str(blueprint.get("detail", ""))
	_sync()

func _sync() -> void:
	if _build_manager == null or _economy == null:
		return
	var active := str(_build_manager.call("active_blueprint_id"))
	for blueprint in _build_manager.call("get_blueprints"):
		var id := str(blueprint.id)
		var button: Button = _buttons.get(id)
		if button == null:
			continue
		var affordable: bool = bool(_economy.call("can_afford", blueprint.cost))
		button.disabled = not affordable
		button.text = ("▶ " if id == active else "") + _button_text(blueprint)
	_cancel.disabled = active.is_empty()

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
	return "%s  ·  %d materials\n%s" % [str(blueprint.name), int(blueprint.cost), str(blueprint.detail)]
