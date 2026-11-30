extends VBoxContainer

const PortalGate = preload("res://scripts/components/portal_gate.gd")
const InterfaceStyle = preload("res://scripts/interface_style.gd")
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
	power_button = InterfaceStyle.button(self, "", true)
	power_button.toggled.connect(gate.set_open)
	summon_button = InterfaceStyle.button(self, "SUMMON REINFORCEMENTS")
	summon_button.tooltip_text = "Call %d allied constructs through the gate. Costs %d materials." % [gate.squad_size, roundi(gate.summon_cost)]
	summon_button.pressed.connect(gate.summon_reinforcements)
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
