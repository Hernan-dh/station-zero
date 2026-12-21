extends RefCounted
## Discover root combat scenes, including exported .remap files, once per run.
static var _cache: Array[Dictionary] = []
static func units() -> Array[Dictionary]:
	if not _cache.is_empty():
		return _cache
	var construct = preload("res://scripts/components/reinforcement.gd").new()
	_cache.append(_entry("construct", "Aether Construct", null, construct))
	construct.free()
	for filename in DirAccess.get_files_at("res://scenes"):
		var path := filename.trim_suffix(".remap")
		if not path.ends_with(".tscn"):
			continue
		var scene := load("res://scenes/" + path) as PackedScene
		if scene == null:
			continue
		var state := scene.get_state()
		var script: Script
		for index in state.get_node_property_count(0):
			if state.get_node_property_name(0, index) == &"script":
				script = state.get_node_property_value(0, index) as Script
		var base := script
		var combat := false
		while base != null:
			if base.resource_path == "res://scripts/components/combat_unit.gd":
				combat = true
				break
			base = base.get_base_script()
		if not combat:
			continue
		var unit := scene.instantiate() as Node3D
		var id := path.get_basename()
		if id == "votive_twin":
			id = "votive_twins"
		_cache.append(_entry(id, str(unit.get_meta(&"display_name", id.capitalize())), scene, unit))
		unit.free()
	return _cache

static func _entry(id: String, title: String, scene: PackedScene, unit: Node) -> Dictionary:
	# Per-unit balance includes signature abilities and permanence. New units
	# receive a stat-derived fallback until deliberately tuned.
	var balance := {"construct": Vector2(25, 18), "mire_brute": Vector2(65, 26),
		"storm_mantis": Vector2(75, 28), "sunlance_sentinel": Vector2(140, 42),
		"shard_swarm": Vector2(60, 24), "phantom_reaver": Vector2(55, 22),
		"spore_cannoneer": Vector2(80, 30), "gloam_skater": Vector2(80, 30),
		"backspool": Vector2(95, 34), "votive_twins": Vector2(60, 28), "lacquer_asp": Vector2(60, 24)}
	var strength := float(unit.get("max_health")) * 0.25 + float(unit.get("attack_damage")) / maxf(0.1, float(unit.get("attack_interval"))) * 3.0
	var tuning: Vector2 = balance.get(id, Vector2(maxf(20, roundf(strength)), clampf(14 + strength * 0.16, 18, 60)))
	return {"cost": tuning.x, "cooldown": tuning.y, "id": id, "name": title, "scene": scene, "health": unit.get("max_health"),
		"damage": unit.get("attack_damage"), "interval": unit.get("attack_interval"),
		"ability": unit.get("ability_description")}
