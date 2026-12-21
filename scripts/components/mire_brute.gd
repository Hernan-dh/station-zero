extends "res://scripts/components/combat_unit.gd"

const FactionScript = preload("res://scripts/components/combat_faction.gd")
const NavigatorScript = preload("res://scripts/components/enemy_navigator.gd")
const AbilityScript = preload("res://scripts/components/unit_ability.gd")

const VAPOR_ABILITY_ID := &"toxic_vapor"

@export var vapor_enabled := true:
	set(value):
		vapor_enabled = value
		if is_node_ready():
			$ToxicVapor.emitting = value
@export_range(0.0, 12.0) var vapor_radius := 4.6
@export_range(0.0, 100.0) var vapor_damage := 6.0
@export_range(0.2, 30.0) var vapor_interval := 2.4

var _vapor_ability: Resource

func _init() -> void:
	ability_description = "Toxic Vapor: pulses damage against nearby hostile units."
	faction = FactionScript.ENEMY
	max_health = 130.0
	health = 130.0
	travel_speed = 2.5
	aim_height = 1.7
	attack_damage = 22.0
	attack_interval = 1.6
	attack_range = 3.4
	auto_engage = true
	engagement_range = 6.0
	requires_line_of_sight = true

func _ready() -> void:
	if portrait_mode:
		return
	$ToxicVapor.emitting = vapor_enabled
	_configure_vapor_ability()
	if _vapor_ability != null and not abilities.has(_vapor_ability):
		abilities.append(_vapor_ability)
	_setup_navigation()
	super._ready()

func _configure_vapor_ability() -> void:
	_vapor_ability = AbilityScript.new()
	_vapor_ability.set("id", VAPOR_ABILITY_ID)
	_vapor_ability.set("display_name", "Toxic Vapor")
	_vapor_ability.set("cooldown", vapor_interval)
	_vapor_ability.set("range", vapor_radius)
	_vapor_ability.set("radius", vapor_radius)
	_vapor_ability.set("damage", vapor_damage)
	_vapor_ability.set("requires_target", false)
	_vapor_ability.set("affects_structures", false)

func _setup_navigation() -> void:
	var navigator := get_node_or_null("Navigator")
	if navigator == null:
		navigator = NavigatorScript.new()
		navigator.name = "Navigator"
		navigator.set("ground_offset", 0.14)
		add_child(navigator)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _defeated or not vapor_enabled or _vapor_ability == null:
		return
	_vapor_ability.set("cooldown", vapor_interval)
	_vapor_ability.set("range", vapor_radius)
	_vapor_ability.set("radius", vapor_radius)
	_vapor_ability.set("damage", vapor_damage)
	if ability_ready(VAPOR_ABILITY_ID):
		use_ability(VAPOR_ABILITY_ID)

func _animation_clip_aliases() -> Dictionary:
	return {"movement": ["Lumber"]}

func _on_unit_death() -> void:
	vapor_enabled = false
