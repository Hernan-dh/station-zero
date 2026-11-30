extends VBoxContainer

const Beacon = preload("res://scripts/components/navigation_beacon.gd")
const InterfaceStyle = preload("res://scripts/interface_style.gd")
var _beacon: Beacon
var _status: Label
var _contacts: Label
var power_button: Button

func bind(beacon: Beacon) -> void:
	_beacon = beacon
	InterfaceStyle.panel_separation(self)
	_status = InterfaceStyle.status(self, InterfaceStyle.TEAL)
	_contacts = InterfaceStyle.label(self, "", InterfaceStyle.FONT_BODY, InterfaceStyle.MUTED, Vector2.ZERO)
	InterfaceStyle.label(self, "DETECTION %.0f m   /   TURRET UPLINK +%.0f%%" % [
		beacon.detection_radius, beacon.tracking_range_bonus * 100.0],
		InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	power_button = InterfaceStyle.button(self, "", true)
	power_button.toggled.connect(_beacon.set_enabled)
	InterfaceStyle.bind_state(_beacon.state_changed, _sync_state)

func _sync_state() -> void:
	var enabled := _beacon.is_enabled()
	_status.text = _beacon.status_text()
	_contacts.text = "DETECTED CONTACTS   %d" % _beacon.get_detected_contacts().size()
	power_button.set_pressed_no_signal(enabled)
	power_button.text = "BEACON ON  ·  TURN OFF" if enabled else "BEACON OFF  ·  TURN ON"
