extends VBoxContainer

const Habitat = preload("res://scripts/components/habitat.gd")
const InterfaceStyle = preload("res://scripts/interface_style.gd")
const ECONOMY_GROUP := &"economy"
var _habitat: Habitat
var _status: Label
var _integrity: Label
var _bar: ProgressBar
var _repair_button: Button

func bind(habitat: Habitat) -> void:
	_habitat = habitat
	InterfaceStyle.panel_separation(self)
	_status = InterfaceStyle.status(self, InterfaceStyle.ACCENT)
	_integrity = InterfaceStyle.label(self, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.IVORY, Vector2.ZERO)
	_bar = InterfaceStyle.progress(self, InterfaceStyle.BAR_HEIGHT, InterfaceStyle.TEAL, InterfaceStyle.BAR_BG)
	_bar.max_value = maxf(1.0, habitat.max_health)
	_repair_button = InterfaceStyle.button(self, "REPAIR HABITAT")
	_repair_button.tooltip_text = "Spend construction materials to restore habitat integrity."
	_repair_button.pressed.connect(_repair)
	InterfaceStyle.label(self, "CENTRAL OBJECTIVE   /   LOSS ENDS THE RUN", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	InterfaceStyle.bind_state(habitat.state_changed, _sync)

func _repair() -> void:
	_habitat.repair(_habitat.repair_amount())
	_sync()

func _sync() -> void:
	if not is_inside_tree():
		return
	_status.text = _habitat.status_text()
	_integrity.text = "INTEGRITY   %d / %d" % [roundi(_habitat.health), roundi(_habitat.max_health)]
	_bar.value = _habitat.health
	var amount := _habitat.repair_amount()
	var cost := _habitat.repair_cost_for(minf(amount, _habitat.missing_health()))
	_repair_button.text = "REPAIR %d%%   /   %d MATERIALS" % [roundi(_habitat.repair_fraction * 100.0), cost]
	var economy := get_tree().get_first_node_in_group(ECONOMY_GROUP)
	var affordable := economy == null or bool(economy.call("can_afford", float(cost)))
	_repair_button.disabled = _habitat.missing_health() <= 0.0 or not affordable
