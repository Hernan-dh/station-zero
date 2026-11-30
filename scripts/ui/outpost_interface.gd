extends CanvasLayer

const InterfaceStyle = preload("res://scripts/interface_style.gd")
const BeaconControls = preload("res://scripts/ui/beacon_controls.gd")
const ArrayControls = preload("res://scripts/ui/array_controls.gd")
const SelectionUI = preload("res://scripts/selection_ui.gd")
const Beacon = preload("res://scripts/components/navigation_beacon.gd")
const CommunicationsArray = preload("res://scripts/components/communications_array.gd")
const ArcLauncher = preload("res://scripts/components/arc_launcher.gd")
const ArcLauncherControls = preload("res://scripts/ui/arc_launcher_controls.gd")
const ShieldGenerator = preload("res://scripts/components/shield_generator.gd")
const ShieldGeneratorControls = preload("res://scripts/ui/shield_generator_controls.gd")
const PortalGate = preload("res://scripts/components/portal_gate.gd")
const PortalGateControls = preload("res://scripts/ui/portal_gate_controls.gd")
const AetherRelay = preload("res://scripts/components/aether_relay.gd")
const AetherRelayControls = preload("res://scripts/ui/aether_relay_controls.gd")
const SunfallArray = preload("res://scripts/components/sunfall_array.gd")
const SunfallArrayControls = preload("res://scripts/ui/sunfall_array_controls.gd")
const SolarArray = preload("res://scripts/components/solar_array.gd")
const SolarArrayControls = preload("res://scripts/ui/solar_array_controls.gd")
const ServiceCrate = preload("res://scripts/components/service_crate.gd")
const ServiceCrateControls = preload("res://scripts/ui/service_crate_controls.gd")
const CommunicationsAntenna = preload("res://scripts/components/communications_antenna.gd")
const AntennaControls = preload("res://scripts/ui/antenna_controls.gd")
const Fortification = preload("res://scripts/components/fortification.gd")
const FortificationControls = preload("res://scripts/ui/fortification_controls.gd")
const Habitat = preload("res://scripts/components/habitat.gd")
const HabitatControls = preload("res://scripts/ui/habitat_controls.gd")
const EconomyHud = preload("res://scripts/ui/economy_hud.gd")
const BuildMenu = preload("res://scripts/ui/build_menu.gd")
const SurvivalHud = preload("res://scripts/ui/survival_hud.gd")
const IVORY = InterfaceStyle.IVORY
const TEAL = InterfaceStyle.TEAL

@export var selection_ui: SelectionUI
@export var beacon: Beacon
@export var communications_array: CommunicationsArray
@export var arc_launcher: ArcLauncher
@export var shield_generator: ShieldGenerator
@export var portal_gate: PortalGate
@export var aether_relay: AetherRelay
@export var sunfall_array: SunfallArray
@export var economy: Node
@export var build_manager: Node
@export var wave_director: Node

var _hud: EconomyHud
var _survival_hud: Control
var _bound_controls: Dictionary = {}
var _control_registry: Array = [
	{"type": ArcLauncher, "control": ArcLauncherControls, "panel_top": InterfaceStyle.PANEL_TOP_ARC},
	{"type": ShieldGenerator, "control": ShieldGeneratorControls, "panel_top": InterfaceStyle.PANEL_TOP_SHIELD},
	{"type": PortalGate, "control": PortalGateControls, "panel_top": InterfaceStyle.PANEL_TOP_PORTAL},
	{"type": AetherRelay, "control": AetherRelayControls, "panel_top": InterfaceStyle.PANEL_TOP_RELAY},
	{"type": SunfallArray, "control": SunfallArrayControls, "panel_top": InterfaceStyle.PANEL_TOP_SUNFALL},
	{"type": SolarArray, "control": SolarArrayControls, "panel_top": InterfaceStyle.PANEL_TOP_SOLAR},
	{"type": CommunicationsAntenna, "control": AntennaControls, "panel_top": InterfaceStyle.PANEL_TOP_ANTENNA},
	{"type": ServiceCrate, "control": ServiceCrateControls, "panel_top": InterfaceStyle.PANEL_TOP_CRATE},
	{"type": Fortification, "control": FortificationControls, "panel_top": InterfaceStyle.PANEL_TOP_FORT},
	{"type": Habitat, "control": HabitatControls, "panel_top": InterfaceStyle.PANEL_TOP_HABITAT},
	{"type": Beacon, "control": BeaconControls, "panel_top": InterfaceStyle.PANEL_TOP_BEACON},
	{"type": CommunicationsArray, "control": ArrayControls, "panel_top": InterfaceStyle.PANEL_TOP_ARRAY},
]

func _ready() -> void:
	var ui := Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ui)
	InterfaceStyle.label(ui, "S T A T I O N   Z E R O", InterfaceStyle.FONT_TITLE, IVORY, InterfaceStyle.HEADER_POSITION)
	InterfaceStyle.label(ui, "SELENE REACH   /   CRYSTAL HIGHLANDS", InterfaceStyle.FONT_BODY, InterfaceStyle.MUTED, InterfaceStyle.SUBTITLE_POSITION)
	var accent := ColorRect.new()
	accent.position = InterfaceStyle.ACCENT_POSITION
	accent.size = InterfaceStyle.ACCENT_SIZE
	accent.color = InterfaceStyle.ACCENT
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(accent)
	if economy != null:
		_hud = EconomyHud.new()
		ui.add_child(_hud)
		_hud.bind(economy)
	if economy != null and build_manager != null:
		var build_menu := BuildMenu.new()
		ui.add_child(build_menu)
		build_menu.bind(economy, build_manager)
		build_manager.structure_built.connect(_on_structure_built)
		build_manager.structure_demolished.connect(_on_bound_destroyed)
		build_manager.notice.connect(_on_build_notice)
	var director := _find_wave_director()
	if director != null:
		_survival_hud = SurvivalHud.new()
		ui.add_child(_survival_hud)
		_survival_hud.bind(director)
	# A single registry-driven pass binds every equipment panel, including the
	# controls constructed at runtime. No per-type wiring is repeated here.
	call_deferred("_bind_scene_controls")
	var footer := Control.new()
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.position.y = InterfaceStyle.FOOTER_Y
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(footer)
	InterfaceStyle.label(footer, "●  OUTPOST ONLINE", InterfaceStyle.FONT_VALUE, TEAL, Vector2(InterfaceStyle.FOOTER_LEFT, InterfaceStyle.FOOTER_TEXT_Y))
	InterfaceStyle.label(footer, "SECTOR 00   /   OPEN BATTLEFIELD", InterfaceStyle.FONT_BODY, InterfaceStyle.MUTED, Vector2(InterfaceStyle.FOOTER_LEFT, InterfaceStyle.FOOTER_SUBTITLE_Y))

func _find_wave_director() -> Node:
	if wave_director != null:
		return wave_director
	var director := get_tree().get_first_node_in_group("wave_director")
	if director != null:
		return director
	return get_node_or_null("../Battlefield/WaveDirector")

func _on_build_notice(message: String, is_error: bool) -> void:
	if _hud != null:
		_hud.show_notice(message, is_error)

func _on_structure_built(target: Node3D) -> void:
	_bind_target(target)

func _bind_scene_controls() -> void:
	# Explicit scene exports bind the preplaced equipment; the group pass below
	# remains the fallback and also catches structures created at runtime.
	for node in [beacon, communications_array, arc_launcher, shield_generator,
			portal_gate, aether_relay, sunfall_array]:
		if node is Node3D:
			_bind_target(node as Node3D)
	var groups := [
		&"navigation_beacons", &"communications_arrays", &"comms_antennas",
		&"solar_arrays", &"material_storage", &"fortifications", &"habitat",
		&"defense_turrets", &"shield_generators", &"sunfall_arrays",
		&"aether_relays", &"portal_gates",
	]
	for group in groups:
		for node in get_tree().get_nodes_in_group(group):
			if node is Node3D:
				_bind_target(node as Node3D)

func _bind_target(target: Node3D) -> void:
	var entry := _controls_for(target)
	if entry.is_empty():
		return
	_bind_controls(target, entry.control, entry.panel_top)

func _bind_controls(target: Node3D, controls: Control, panel_top: float) -> void:
	if target == null or controls == null or not is_instance_valid(target) or not is_instance_valid(controls):
		return
	if _bound_controls.has(target):
		controls.queue_free()
		return
	_bound_controls[target] = true
	selection_ui.add_object_controls(target, controls, panel_top)
	if target.has_signal("destroyed") and not target.is_connected("destroyed", _on_bound_destroyed):
		target.connect("destroyed", _on_bound_destroyed.bind(target))

func _controls_for(target: Node3D) -> Dictionary:
	for entry in _control_registry:
		if not is_instance_of(target, entry.type):
			continue
		var control: Control = entry.control.new()
		control.call("bind", target)
		return {"control": control, "panel_top": entry.panel_top}
	return {}

func _on_bound_destroyed(target: Node3D) -> void:
	_bound_controls.erase(target)
	selection_ui.remove_object_controls(target)
