extends VBoxContainer

const ServiceCrate = preload("res://scripts/components/service_crate.gd")
const InterfaceStyle = preload("res://scripts/interface_style.gd")
const ECONOMY_GROUP := &"economy"
var _crate: ServiceCrate
var _status: Label
var _storage: Label
var _integrity: Label

func bind(crate: ServiceCrate) -> void:
	_crate = crate
	InterfaceStyle.panel_separation(self)
	_status = InterfaceStyle.status(self, InterfaceStyle.TEAL)
	_storage = InterfaceStyle.label(self, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.IVORY, Vector2.ZERO)
	_integrity = InterfaceStyle.label(self, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	InterfaceStyle.label(self, "CONSTRUCTION MATERIAL RESERVE", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	InterfaceStyle.bind_state(crate.state_changed, _sync)

func _sync() -> void:
	if not is_inside_tree():
		return
	_status.text = _crate.status_text()
	var economy := get_tree().get_first_node_in_group(ECONOMY_GROUP)
	var total := float(_crate.storage_capacity())
	if economy != null and economy.has_method("get_material_capacity"):
		total = float(economy.call("get_material_capacity"))
	_storage.text = "OUTPOST STORAGE   %d MATERIALS" % roundi(total)
	_integrity.text = "CRATE INTEGRITY   %d / %d" % [roundi(_crate.health), roundi(_crate.max_health)]
