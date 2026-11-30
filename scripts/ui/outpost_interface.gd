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
		build_manager.notice.connect(_on_build_notice)
	var director := _find_wave_director()
	if director != null:
		_survival_hud = SurvivalHud.new()
		ui.add_child(_survival_hud)
		_survival_hud.bind(director)
	var beacon_controls := BeaconControls.new()
	beacon_controls.bind(beacon)
	selection_ui.add_object_controls(beacon, beacon_controls, InterfaceStyle.PANEL_TOP_BEACON)
	var array_controls := ArrayControls.new()
	array_controls.bind(communications_array)
	selection_ui.add_object_controls(communications_array, array_controls, InterfaceStyle.PANEL_TOP_ARRAY)
	var arc_controls := ArcLauncherControls.new()
	arc_controls.bind(arc_launcher)
	selection_ui.add_object_controls(arc_launcher, arc_controls, InterfaceStyle.PANEL_TOP_ARC)
	var shield_controls := ShieldGeneratorControls.new()
	shield_controls.bind(shield_generator)
	selection_ui.add_object_controls(shield_generator, shield_controls, InterfaceStyle.PANEL_TOP_SHIELD)
	var portal_controls := PortalGateControls.new()
	portal_controls.bind(portal_gate)
	selection_ui.add_object_controls(portal_gate, portal_controls, InterfaceStyle.PANEL_TOP_PORTAL)
	var relay_controls := AetherRelayControls.new()
	relay_controls.bind(aether_relay)
	selection_ui.add_object_controls(aether_relay, relay_controls, InterfaceStyle.PANEL_TOP_RELAY)
	var sunfall_controls := SunfallArrayControls.new()
	sunfall_controls.bind(sunfall_array)
	selection_ui.add_object_controls(sunfall_array, sunfall_controls, InterfaceStyle.PANEL_TOP_SUNFALL)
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
	var controls: Control
	var panel_top := InterfaceStyle.PANEL_TOP_ARC
	if target is ArcLauncher:
		var arc_controls := ArcLauncherControls.new()
		arc_controls.bind(target)
		controls = arc_controls
		panel_top = InterfaceStyle.PANEL_TOP_ARC
	elif target is ShieldGenerator:
		var shield_controls := ShieldGeneratorControls.new()
		shield_controls.bind(target)
		controls = shield_controls
		panel_top = InterfaceStyle.PANEL_TOP_SHIELD
	elif target is PortalGate:
		var portal_controls := PortalGateControls.new()
		portal_controls.bind(target)
		controls = portal_controls
		panel_top = InterfaceStyle.PANEL_TOP_PORTAL
	elif target is AetherRelay:
		var relay_controls := AetherRelayControls.new()
		relay_controls.bind(target)
		controls = relay_controls
		panel_top = InterfaceStyle.PANEL_TOP_RELAY
	elif target is SunfallArray:
		var sunfall_controls := SunfallArrayControls.new()
		sunfall_controls.bind(target)
		controls = sunfall_controls
		panel_top = InterfaceStyle.PANEL_TOP_SUNFALL
	else:
		return
	selection_ui.add_object_controls(target, controls, panel_top)
	target.connect("destroyed", _on_built_structure_destroyed.bind(target))

func _on_built_structure_destroyed(target: Node3D) -> void:
	selection_ui.remove_object_controls(target)

