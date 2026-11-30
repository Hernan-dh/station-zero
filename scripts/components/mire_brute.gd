extends "res://scripts/components/combat_unit.gd"

const FactionScript = preload("res://scripts/components/combat_faction.gd")
const NavigatorScript = preload("res://scripts/components/enemy_navigator.gd")

@export var vapor_enabled := true:
	set(value):
		vapor_enabled = value
		if is_node_ready():
			$ToxicVapor.emitting = value

func _init() -> void:
	faction = FactionScript.ENEMY
	max_health = 100.0
	health = 100.0
	travel_speed = 2.5
	aim_height = 1.7
	attack_damage = 6.0
	attack_interval = 1.5
	attack_range = 3.0

func _ready() -> void:
	$ToxicVapor.emitting = vapor_enabled
	_setup_navigation()
	super._ready()

func _setup_navigation() -> void:
	var navigator := get_node_or_null("Navigator")
	if navigator == null:
		navigator = NavigatorScript.new()
		navigator.name = "Navigator"
		navigator.set("ground_offset", 0.14)
		navigator.set("attack_damage", attack_damage)
		navigator.set("attack_interval", attack_interval)
		navigator.set("attack_range", attack_range)
		add_child(navigator)

func _animation_clip_aliases() -> Dictionary:
	return {"movement": ["Lumber"]}

func _on_unit_death() -> void:
	vapor_enabled = false
