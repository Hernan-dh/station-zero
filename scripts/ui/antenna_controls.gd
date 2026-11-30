extends VBoxContainer

const CommunicationsAntenna = preload("res://scripts/components/communications_antenna.gd")
const InterfaceStyle = preload("res://scripts/interface_style.gd")
var _antenna: CommunicationsAntenna
var _status: Label
var _coverage: Label
var _integrity: Label

func bind(antenna: CommunicationsAntenna) -> void:
	_antenna = antenna
	InterfaceStyle.panel_separation(self)
	_status = InterfaceStyle.status(self, InterfaceStyle.TEAL)
	_coverage = InterfaceStyle.label(self, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.IVORY, Vector2.ZERO)
	_integrity = InterfaceStyle.label(self, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	InterfaceStyle.label(self, "RELAY MAST   /   EXTENDS ARRAY COVERAGE", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	InterfaceStyle.bind_state(antenna.state_changed, _sync)

func _sync() -> void:
	_status.text = _antenna.status_text()
	_coverage.text = "COVERAGE   +%d WAVE INTEL" % _antenna.coverage()
	_integrity.text = "INTEGRITY   %d / %d" % [roundi(_antenna.health), roundi(_antenna.max_health)]
