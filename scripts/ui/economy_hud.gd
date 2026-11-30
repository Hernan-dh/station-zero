extends PanelContainer
## Resource HUD for construction materials, stored energy and the power grid.

const InterfaceStyle = preload("res://scripts/interface_style.gd")

const PANEL_TOP := 76.0
const NOTICE_SECONDS := 3.5

var _economy: Node
var _materials: Label
var _energy_label: Label
var _energy_bar: ProgressBar
var _grid: Label
var _status: Label
var _notice: Label
var _notice_timer := 0.0

func bind(economy: Node) -> void:
	_economy = economy
	_build()
	economy.changed.connect(_sync)
	_sync()

func _process(delta: float) -> void:
	if _notice_timer <= 0.0:
		return
	_notice_timer = maxf(0.0, _notice_timer - delta)
	if _notice_timer <= 0.0:
		_notice.text = ""

func show_notice(message: String, is_error := false) -> void:
	_notice.text = message
	_notice.add_theme_color_override("font_color", InterfaceStyle.ACCENT if is_error else InterfaceStyle.TEAL)
	_notice_timer = NOTICE_SECONDS

func _build() -> void:
	custom_minimum_size = Vector2(InterfaceStyle.PANEL_WIDTH, 0)
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -38.0 - InterfaceStyle.PANEL_WIDTH
	offset_right = -38.0
	offset_top = PANEL_TOP
	offset_bottom = PANEL_TOP + 176.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", InterfaceStyle.panel_style(InterfaceStyle.TEAL))

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", InterfaceStyle.SELECTION_SEPARATION)
	add_child(box)
	InterfaceStyle.label(box, "OUTPOST LOGISTICS", InterfaceStyle.FONT_CAPTION, InterfaceStyle.TEAL, Vector2.ZERO)
	_materials = InterfaceStyle.label(box, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.IVORY, Vector2.ZERO)
	_energy_label = InterfaceStyle.label(box, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.IVORY, Vector2.ZERO)
	_energy_bar = InterfaceStyle.progress(box, InterfaceStyle.BAR_HEIGHT_SMALL, InterfaceStyle.TEAL, InterfaceStyle.BAR_BG)
	_grid = InterfaceStyle.label(box, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	_status = InterfaceStyle.label(box, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.TEAL, Vector2.ZERO)
	_notice = InterfaceStyle.label(box, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.ACCENT, Vector2.ZERO)

func _sync() -> void:
	if _economy == null:
		return
	var materials: int = int(_economy.call("get_materials"))
	var energy: float = float(_economy.call("get_energy"))
	var capacity: float = float(_economy.get("energy_capacity"))
	var material_capacity := float(_economy.call("get_material_capacity"))
	var generation: int = roundi(float(_economy.call("get_generation")))
	var demand: int = roundi(float(_economy.call("get_demand")))
	_materials.text = "CONSTRUCTION MATERIALS   %d / %d" % [materials, roundi(material_capacity)]
	_energy_label.text = "ENERGY   %d / %d" % [roundi(energy), roundi(capacity)]
	_energy_bar.max_value = maxf(capacity, 1.0)
	_energy_bar.value = energy
	_grid.text = "GRID OUTPUT %d   /   DRAW %d" % [generation, demand]
	var shortage: bool = bool(_economy.call("has_shortage"))
	_status.text = str(_economy.call("grid_status_text"))
	_status.add_theme_color_override("font_color", InterfaceStyle.ACCENT if shortage else InterfaceStyle.TEAL)
