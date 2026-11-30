extends VBoxContainer

const SolarArray = preload("res://scripts/components/solar_array.gd")
const InterfaceStyle = preload("res://scripts/interface_style.gd")
var _array: SolarArray
var _status: Label
var _output: Label
var _output_bar: ProgressBar

func bind(array: SolarArray) -> void:
	_array = array
	InterfaceStyle.panel_separation(self)
	_status = InterfaceStyle.status(self, InterfaceStyle.TEAL)
	_output = InterfaceStyle.label(self, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.IVORY, Vector2.ZERO)
	_output_bar = InterfaceStyle.progress(self, InterfaceStyle.BAR_HEIGHT_SMALL, InterfaceStyle.TEAL, InterfaceStyle.BAR_BG)
	_output_bar.max_value = maxf(1.0, array.energy_generation)
	InterfaceStyle.label(self, "PHOTOVOLTAIC GRID FEED   /   %d POWER" % roundi(array.energy_generation), InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	InterfaceStyle.bind_state(array.state_changed, _sync)

func _sync() -> void:
	_status.text = _array.status_text()
	_output.text = "GENERATION   %d POWER" % roundi(_array.output())
	_output_bar.value = _array.output()
