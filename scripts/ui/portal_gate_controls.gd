extends VBoxContainer

const PortalGate = preload("res://scripts/components/portal_gate.gd")
const InterfaceStyle = preload("res://scripts/interface_style.gd")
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
	InterfaceStyle.bind_state(gate.state_changed, _sync)

func _sync() -> void:
	_status.text = _gate.status_text()
	for index in _gate.SUMMON_UNITS.size():
		if _gate.SUMMON_UNITS[index].id == _gate.auto_unit:
			auto_selector.select(index)
	for id in _unit_buttons:
		_unit_buttons[id].set_pressed_no_signal(id == _gate.selected_unit)
	selected_summary.text = str(_gate.selected_blueprint().name).to_upper()
	auto_summary.text = "AUTO UNIT: " + str(_gate.blueprint_for(_gate.auto_unit).name)
	var plan := _gate.summon_plan()
	summon_button.text = "SUMMON %d" % plan.count
	summon_terms.text = "%d MATERIALS\n%.1fs COOLDOWN" % [roundi(plan.cost), _gate.effective_summon_cooldown()]
	summon_button.tooltip_text = "Summon %d allies for %d materials." % [plan.count, roundi(plan.cost)]
	_aperture_label.text = "APERTURE   %03d%%" % roundi(_gate.aperture * 100.0)
	_aperture_bar.value = _gate.aperture * 100.0
	_summon_label.text = "SQUAD %d / %d   /   NEXT CALL %s" % [
		_gate.active_allies(), _gate.max_active_allies,
		"READY" if _gate.summon_ready() else "%.0f s" % _gate.summon_time_remaining()]
	power_button.set_pressed_no_signal(_gate.requested_open)
	power_button.text = "CLOSE GATE" if _gate.requested_open else "OPEN GATE"
	summon_button.disabled = not _gate.summon_ready()
	auto_button.set_pressed_no_signal(_gate.auto_summon)
	pulse_button.disabled = not _gate.is_open() or _gate.pulse > 0.0

## Reserve the fixed controls first; only the roster consumes remaining space.
func fit_available_height(available: float) -> void:
	if roster_scroll == null:
		return
	var fixed := get_combined_minimum_size().y - roster_scroll.custom_minimum_size.y
	roster_scroll.custom_minimum_size.y = clampf(available - fixed, 40.0, 300.0)
