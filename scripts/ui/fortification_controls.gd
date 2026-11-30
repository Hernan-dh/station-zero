extends VBoxContainer

const Fortification = preload("res://scripts/components/fortification.gd")
const InterfaceStyle = preload("res://scripts/interface_style.gd")
var _fort: Fortification
var _status: Label
var _integrity: Label
var _bar: ProgressBar

func bind(fort: Fortification) -> void:
	_fort = fort
	InterfaceStyle.panel_separation(self)
	_status = InterfaceStyle.status(self, InterfaceStyle.TEAL)
	_integrity = InterfaceStyle.label(self, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.IVORY, Vector2.ZERO)
	_bar = InterfaceStyle.progress(self, InterfaceStyle.BAR_HEIGHT_SMALL, InterfaceStyle.TEAL, InterfaceStyle.BAR_BG)
	_bar.max_value = maxf(1.0, fort.max_health)
	InterfaceStyle.label(self, "DESTRUCTIBLE BARRIER   /   BLOCKS GROUND ROUTES", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	InterfaceStyle.bind_state(fort.state_changed, _sync)

func _sync() -> void:
	_status.text = _fort.status_text()
	_integrity.text = "BARRIER INTEGRITY   %d / %d" % [roundi(_fort.health), roundi(_fort.max_health)]
	_bar.value = _fort.health
