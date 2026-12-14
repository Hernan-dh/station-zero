extends Control
## Survival HUD: Habitat integrity, wave progress, active hostiles, the next
## wave countdown, and the defeat overlay with its restart action.

const InterfaceStyle = preload("res://scripts/interface_style.gd")

const PANEL_TOP := 96.0
const PANEL_HEIGHT := 232.0
const NOTICE_SECONDS := 4.0
const OVERLAY_BG := Color(0.035, 0.043, 0.055, 0.82)
const CARD_WIDTH := 470.0
const BEACON_GROUP := &"navigation_beacons"
const COMMS_GROUP := &"communications_arrays"

var _director: Node
var _panel: PanelContainer
var _wave_label: Label
var _phase_label: Label
var _health_label: Label
var _health_bar: ProgressBar
var _enemy_label: Label
var _detect_label: Label
var _intel_label: Label
var _time_label: Label
var _notice: Label
var _overlay: Control
var _defeat_detail: Label
var _notice_timer := 0.0
var _low_health := false
var _max_health := 0.0

func bind(director: Node) -> void:
	_director = director
	_build()
	if director.has_signal("wave_completed"):
		director.connect("wave_completed", _on_wave_completed)
	if director.has_signal("notice"):
		director.connect("notice", _on_notice)
	if director.has_signal("game_over"):
		director.connect("game_over", _on_game_over)
	_sync()

func _process(delta: float) -> void:
	if _notice_timer > 0.0:
		_notice_timer = maxf(0.0, _notice_timer - delta)
		if _notice_timer <= 0.0:
			_notice.text = ""
	_sync()

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_panel = PanelContainer.new()
	_panel.name = "WaveHud"
	_panel.custom_minimum_size = Vector2(InterfaceStyle.PANEL_WIDTH, 0)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_panel.offset_left = 38.0
	_panel.offset_right = 38.0 + InterfaceStyle.PANEL_WIDTH
	_panel.offset_top = PANEL_TOP
	_panel.offset_bottom = PANEL_TOP + PANEL_HEIGHT
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_theme_stylebox_override("panel", InterfaceStyle.panel_style(InterfaceStyle.TEAL))
	add_child(_panel)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	_panel.add_child(box)
	InterfaceStyle.label(box, "SURVIVAL", InterfaceStyle.FONT_CAPTION, InterfaceStyle.TEAL, Vector2.ZERO)
	_wave_label = InterfaceStyle.label(box, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.IVORY, Vector2.ZERO)
	_wave_label.name = "WaveLabel"
	_phase_label = InterfaceStyle.label(box, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	_phase_label.name = "WavePhaseLabel"
	_health_label = InterfaceStyle.label(box, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.IVORY, Vector2.ZERO)
	_health_label.name = "HabitatHealthLabel"
	_health_bar = InterfaceStyle.progress(box, InterfaceStyle.BAR_HEIGHT_SMALL, InterfaceStyle.TEAL, InterfaceStyle.BAR_BG)
	_health_bar.name = "HabitatHealthBar"
	_enemy_label = InterfaceStyle.label(box, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.IVORY, Vector2.ZERO)
	_enemy_label.name = "EnemyCountLabel"
	_detect_label = InterfaceStyle.label(box, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.TEAL, Vector2.ZERO)
	_detect_label.name = "DetectionLabel"
	_intel_label = InterfaceStyle.label(box, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	_intel_label.name = "IntelLabel"
	_time_label = InterfaceStyle.label(box, "", InterfaceStyle.FONT_VALUE, InterfaceStyle.ACCENT, Vector2.ZERO)
	_time_label.name = "NextWaveLabel"
	_notice = InterfaceStyle.label(box, "", InterfaceStyle.FONT_CAPTION, InterfaceStyle.TEAL, Vector2.ZERO)
	_notice.name = "WaveNotice"

	_overlay = Control.new()
	_overlay.name = "DefeatOverlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.visible = false
	add_child(_overlay)

	var shade := ColorRect.new()
	shade.name = "Shade"
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = OVERLAY_BG
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(shade)

	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(centre)

	var card := PanelContainer.new()
	card.name = "DefeatCard"
	card.custom_minimum_size = Vector2(CARD_WIDTH, 0)
	card.add_theme_stylebox_override("panel", InterfaceStyle.panel_style(InterfaceStyle.ACCENT))
	centre.add_child(card)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	card.add_child(content)
	InterfaceStyle.label(content, "HABITAT DESTROYED", InterfaceStyle.FONT_TITLE, InterfaceStyle.ACCENT, Vector2.ZERO)
	_defeat_detail = InterfaceStyle.label(content, "", InterfaceStyle.FONT_BODY, InterfaceStyle.IVORY, Vector2.ZERO)
	InterfaceStyle.label(content, "The outpost has fallen. Rebuild the perimeter and try again.",
		InterfaceStyle.FONT_CAPTION, InterfaceStyle.MUTED, Vector2.ZERO)
	var restart := InterfaceStyle.button(content, "RESTART SURVIVAL")
	restart.name = "RestartButton"
	restart.pressed.connect(_restart)

func _sync() -> void:
	if _director == null or not is_instance_valid(_director):
		return
	var phase := StringName(_director.call("get_phase"))
	var wave := int(_director.call("get_wave"))
	var next_wave := int(_director.call("get_next_wave"))
	var remaining := int(_director.call("get_remaining_enemies"))
	var total := int(_director.call("get_wave_total"))
	var time_left := float(_director.call("get_time_until_next_wave"))
	var over := bool(_director.call("is_game_over"))

	match phase:
		&"preparation":
			_wave_label.text = "WAVE %02d INCOMING" % next_wave
			_phase_label.text = "PREPARATION PHASE • BUILD AND REPAIR"
			_time_label.text = "NEXT WAVE IN   %s" % _clock(time_left)
		&"combat":
			_wave_label.text = "WAVE %02d" % wave
			_phase_label.text = "WAVE ACTIVE • HOLD THE LINE"
			_time_label.text = "NEXT WAVE   AFTER CLEARANCE"
		_:
			_wave_label.text = "WAVE %02d ENDED" % wave
			_phase_label.text = "OUTPOST LOST"
			_time_label.text = "NEXT WAVE   --"

	_enemy_label.text = "HOSTILES REMAINING   %d%s" % [
		remaining, (" / %d" % total) if phase == &"combat" else ""]
	_sync_detection()
	_sync_intel(next_wave)

	var habitat: Node = _director.call("get_habitat")
	var health := 0.0
	var maximum := _max_health
	if habitat != null and is_instance_valid(habitat):
		health = float(habitat.call("get_health"))
		maximum = float(habitat.call("get_max_health"))
		if maximum > 0.0:
			_max_health = maximum
	health = minf(health, maximum)
	_health_label.text = "HABITAT INTEGRITY   %d / %d" % [roundi(health), roundi(maximum)]
	_health_bar.max_value = maxf(maximum, 1.0)
	_health_bar.value = health
	var low := maximum > 0.0 and health / maximum <= 0.35
	if low != _low_health:
		_low_health = low
		var fill := StyleBoxFlat.new()
		fill.bg_color = InterfaceStyle.ACCENT if low else InterfaceStyle.TEAL
		_health_bar.add_theme_stylebox_override("fill", fill)

	if over and not _overlay.visible:
		_on_game_over(wave)

func _sync_detection() -> void:
	var beacon := get_tree().get_first_node_in_group(BEACON_GROUP)
	if beacon == null or not is_instance_valid(beacon) or not beacon.has_method("is_active"):
		_detect_label.text = "THREAT DETECTION   OFFLINE"
		return
	if not bool(beacon.call("is_active")):
		_detect_label.text = "THREAT DETECTION   OFFLINE"
		return
	var contacts: Array = beacon.call("get_detected_contacts")
	var nearest := float(beacon.call("nearest_contact_distance"))
	if contacts.is_empty():
		_detect_label.text = "BEACON SCANNING   •   NO CONTACTS"
		return
	_detect_label.text = "BEACON TRACKING   %d CONTACTS   /   NEAREST %.0f m" % [contacts.size(), nearest]

func _sync_intel(next_wave: int) -> void:
	var comms := get_tree().get_first_node_in_group(COMMS_GROUP)
	if comms == null or not is_instance_valid(comms) or not comms.has_method("provides_intel"):
		_intel_label.text = "INTEL   OFFLINE"
		return
	if not bool(comms.call("provides_intel")):
		_intel_label.text = "INTEL   OFFLINE • COMMS ARRAY NEEDS POWER"
		return
	var level := int(comms.call("intel_level"))
	var previews: Array = _director.call("get_wave_previews", level)
	var parts := PackedStringArray()
	for preview in previews:
		parts.append(_preview_text(preview))
	_intel_label.text = "INTEL   " + "   /   ".join(parts)

func _preview_text(preview: Dictionary) -> String:
	var elite := "E" if bool(preview.get("elite", false)) else ""
	return "%s W%02d %dB+%dM+%dS+%dC+%dR+%dF+%dG+%dT+%dV+%dA%s" % [
		str(preview.get("pattern", "")) + " " + str(preview.get("directions", "")),
		int(preview.get("wave", 0)), int(preview.get("brutes", 0)),
		int(preview.get("mantises", 0)), int(preview.get("sentinels", 0)),
		int(preview.get("swarms", 0)), int(preview.get("reavers", 0)), int(preview.get("cannoneers", 0)), int(preview.get("skaters", 0)), int(preview.get("backspools", 0)), int(preview.get("twins", 0)), int(preview.get("asps", 0)), elite]

func _on_wave_completed(_wave: int, reward: int) -> void:
	_show_notice("WAVE CLEARED • +%d MATERIALS" % reward, false)

func _on_notice(message: String, is_error: bool) -> void:
	_show_notice(message, is_error)

func _show_notice(message: String, is_error: bool) -> void:
	_notice.text = message
	_notice.add_theme_color_override("font_color", InterfaceStyle.ACCENT if is_error else InterfaceStyle.TEAL)
	_notice_timer = NOTICE_SECONDS

func _on_game_over(wave: int) -> void:
	if _overlay.visible:
		return
	if wave > 0:
		_defeat_detail.text = "The habitat fell during wave %d. The outpost is lost." % wave
	else:
		_defeat_detail.text = "The habitat was lost before the first wave."
	_overlay.visible = true

func _restart() -> void:
	if _director != null and is_instance_valid(_director) and _director.has_method("restart_game"):
		_director.call("restart_game")
		return
	get_tree().call_deferred("reload_current_scene")

func _clock(seconds: float) -> String:
	var whole := maxi(0, ceili(seconds))
	return "%02d:%02d" % [whole / 60, whole % 60]
