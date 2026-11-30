extends VBoxContainer

const SunfallArray = preload("res://scripts/components/sunfall_array.gd")
const InterfaceStyle = preload("res://scripts/interface_style.gd")
var _array: SunfallArray
var _status: Label
var _strike_label: Label
var _charge: ProgressBar
var power_button: Button
var fire_button: Button

func bind(array: SunfallArray) -> void:
	_array = array
	InterfaceStyle.panel_separation(self)
	_status = InterfaceStyle.status(self, InterfaceStyle.STATUS_GOLD)
	InterfaceStyle.label(self, "SOLAR FLUX CAPACITOR", InterfaceStyle.FONT_BODY, InterfaceStyle.IVORY, Vector2.ZERO)
	_charge = InterfaceStyle.progress(self, InterfaceStyle.BAR_HEIGHT)
	_strike_label = InterfaceStyle.label(self, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	InterfaceStyle.label(self, "RANGE %.0f m   /   BLAST %.1f m   /   DAMAGE %.0f" % [array.attack_range, array.effect_radius, array.beam_damage], InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	power_button = InterfaceStyle.button(self, "", true)
	power_button.toggled.connect(array.set_enabled)
	fire_button = InterfaceStyle.button(self, "FIRE ORBITAL STRIKE")
	fire_button.tooltip_text = "Strike the densest hostile cluster in range. Recharges in %.0f seconds." % array.recharge_seconds
	fire_button.pressed.connect(array.fire_beam)
	InterfaceStyle.label(self, "SUNFALL ARRAY   /   ORBITAL STRIKE PYLON", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	InterfaceStyle.bind_state(array.state_changed, _sync)

func _sync() -> void:
	_status.text = _array.status_text()
	_charge.value = _array.charge * 100.0
	_strike_label.text = "CONTACTS IN RANGE   %d   /   CYCLE %.1f s" % [
		_array.contacts_in_range().size(), _array.effective_recharge_seconds()]
	power_button.set_pressed_no_signal(_array.enabled)
	power_button.text = "POWER DOWN ARRAY" if _array.enabled else "ACTIVATE ARRAY"
	fire_button.disabled = not _array.enabled or _array.charge < 1.0 or _array.discharge > 0.0
