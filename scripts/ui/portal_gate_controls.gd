extends VBoxContainer

const PortalGate = preload("res://scripts/components/portal_gate.gd")
const InterfaceStyle = preload("res://scripts/interface_style.gd")
var columns: BoxContainer
var roster_pane: VBoxContainer
var actions_pane: VBoxContainer
var roster_scroll: ScrollContainer
var _unit_buttons: Dictionary = {}
var auto_selector: OptionButton
var summon_terms: Label
var selected_summary: Label
var auto_summary: Label
var _gate: PortalGate
var _status: Label
var _aperture_label: Label
var _summon_label: Label
var _aperture_bar: ProgressBar
var power_button: Button
var summon_button: Button
var auto_button: Button
var pulse_button: Button
var rally_button: Button
var rally_label: Label

func bind(gate: PortalGate) -> void:
	_gate = gate
	InterfaceStyle.panel_separation(self)
	_status = InterfaceStyle.status(self, InterfaceStyle.STATUS_VIOLET)
	_aperture_label = InterfaceStyle.label(self, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.IVORY, Vector2.ZERO)
	_aperture_bar = InterfaceStyle.progress(self, InterfaceStyle.BAR_HEIGHT_SMALL, InterfaceStyle.PORTAL_FILL)
	_summon_label = InterfaceStyle.label(self, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	InterfaceStyle.label(self, "SUMMON UNIT", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	var scroll := ScrollContainer.new()
	roster_scroll = scroll
	scroll.custom_minimum_size = Vector2(0, 230)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var roster := VBoxContainer.new()
	roster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(roster)
	for blueprint in gate.SUMMON_UNITS:
		var card := HBoxContainer.new()
		roster.add_child(card)
		var portrait := preload("res://scripts/ui/unit_portrait.gd").new()
		card.add_child(portrait)
		portrait.setup(blueprint)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_child(info)
		var button := InterfaceStyle.button(info, blueprint.name, true)
		button.pressed.connect(func(): gate.select_unit(blueprint.id))
		_unit_buttons[blueprint.id] = button
		InterfaceStyle.label(info, "HP %d   DMG %d / %.1fs" % [blueprint.health, blueprint.damage, blueprint.interval], InterfaceStyle.FONT_CAPTION, InterfaceStyle.TEAL, Vector2.ZERO)
		InterfaceStyle.label(info, "%d materials each | %ds cooldown" % [blueprint.cost, blueprint.cooldown], InterfaceStyle.FONT_CAPTION, InterfaceStyle.ACCENT, Vector2.ZERO)
		var description := InterfaceStyle.label(info, blueprint.ability, InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		description.custom_minimum_size.x = 155
	power_button = InterfaceStyle.button(self, "", true)
	power_button.toggled.connect(gate.set_open)
	selected_summary = InterfaceStyle.label(self, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.IVORY, Vector2.ZERO)
	var summon_row := HBoxContainer.new()
	add_child(summon_row)
	summon_button = InterfaceStyle.button(summon_row, "SUMMON")
	summon_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summon_terms = InterfaceStyle.label(summon_row, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.ACCENT, Vector2.ZERO)
	summon_button.tooltip_text = "Summon the selected squad."
	summon_button.pressed.connect(gate.summon_reinforcements)
	auto_summary = InterfaceStyle.label(self, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	auto_selector = OptionButton.new()
	for blueprint in gate.SUMMON_UNITS:
		auto_selector.add_item(blueprint.name)
	add_child(auto_selector)
	auto_selector.item_selected.connect(func(index: int): gate.select_auto_unit(gate.SUMMON_UNITS[index].id))
	auto_button = InterfaceStyle.button(self, "AUTO SUMMON", true)
	auto_button.tooltip_text = "Automatically call reinforcements during combat when the gate is ready."
	auto_button.toggled.connect(func(value: bool) -> void: gate.auto_summon = value)
	pulse_button = InterfaceStyle.button(self, "RESONANCE PULSE")
	pulse_button.tooltip_text = "Send a visible energy ripple through the stable vortex."
	pulse_button.pressed.connect(gate.emit_resonance)
	InterfaceStyle.label(self, "ANCIENT GATE   /   CORE APPROACH", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	rally_label = InterfaceStyle.label(self, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.TEAL, Vector2.ZERO)
	rally_button = InterfaceStyle.button(self, "SET RALLY POINT")
	rally_button.pressed.connect(func():
		if gate.setting_rally:
			gate.setting_rally = false
			_sync()
		else:
			gate.begin_rally_selection())
	columns = BoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	add_child(columns)
	roster_pane = VBoxContainer.new()
	roster_pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(roster_pane)
	actions_pane = VBoxContainer.new()
	actions_pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	InterfaceStyle.panel_separation(actions_pane)
	columns.add_child(actions_pane)
	# Keep the roster independent from every gate action and status readout.
	var roster_title: Node = get_child(scroll.get_index() - 1)
	for child in get_children():
		if child == columns:
			continue
		child.reparent(roster_pane if child == scroll or child == roster_title else actions_pane)
	InterfaceStyle.bind_state(gate.state_changed, _sync)

func _sync() -> void:
	_status.text = _gate.status_text()
	rally_button.text = "CANCEL RALLY SELECTION" if _gate.setting_rally else "SET RALLY POINT"
	rally_label.text = "CLICK WALKABLE TERRAIN • ESC TO CANCEL" if _gate.setting_rally else "DEFEND RALLY  %.0f, %.0f" % [_gate.rally_point.x, _gate.rally_point.z]
	for index in _gate.SUMMON_UNITS.size():
		if _gate.SUMMON_UNITS[index].id == _gate.auto_unit:
			auto_selector.select(index)
	for id in _unit_buttons:
		_unit_buttons[id].set_pressed_no_signal(id == _gate.selected_unit)
	selected_summary.text = str(_gate.selected_blueprint().name).to_upper()
	auto_summary.text = "AUTO UNIT: " + str(_gate.blueprint_for(_gate.auto_unit).name)
	auto_selector.tooltip_text = _gate.summon_status(_gate.auto_unit)
	var plan := _gate.summon_plan()
	summon_button.text = "SUMMON %d" % plan.count
	summon_terms.text = "%d MATERIALS\n%.1fs COOLDOWN" % [ceili(plan.cost), _gate.effective_summon_cooldown()]
	summon_button.tooltip_text = "Summon %d allies for %d materials." % [plan.count, roundi(plan.cost)]
	_aperture_label.text = "APERTURE   %03d%%" % roundi(_gate.aperture * 100.0)
	_aperture_bar.value = _gate.aperture * 100.0
	_summon_label.text = "SQUAD %d / %d • %d FREE\n%s" % [
		_gate.active_allies(), _gate.max_active_allies, maxi(0, _gate.max_active_allies - _gate.active_allies()),
		"%.1f s LEFT" % _gate.summon_time_remaining() if _gate.summon_time_remaining() > 0 else "COOLDOWN COMPLETE"]
	summon_button.tooltip_text = _gate.summon_status()
	power_button.set_pressed_no_signal(_gate.requested_open)
	power_button.text = "CLOSE GATE" if _gate.requested_open else "OPEN GATE"
	summon_button.disabled = not _gate.summon_ready()
	auto_button.set_pressed_no_signal(_gate.auto_summon)
	pulse_button.disabled = not _gate.is_open() or _gate.pulse > 0.0

## Wide screens place selection beside actions; narrow screens stack them.
func preferred_panel_width(available: float) -> float:
	columns.vertical = available < 680.0
	roster_pane.custom_minimum_size.x = 0 if columns.vertical else 320
	actions_pane.custom_minimum_size.x = InterfaceStyle.CONTROL_WIDTH
	return minf(available, InterfaceStyle.PANEL_WIDTH if columns.vertical else 680.0)

func fit_available_height(available: float) -> void:
	if roster_scroll == null:
		return
	var title_height := roster_pane.get_combined_minimum_size().y - roster_scroll.custom_minimum_size.y
	var fixed := title_height
	if columns.vertical:
		fixed += actions_pane.get_combined_minimum_size().y + columns.get_theme_constant("separation")
	roster_scroll.custom_minimum_size.y = maxf(40, available - fixed)

