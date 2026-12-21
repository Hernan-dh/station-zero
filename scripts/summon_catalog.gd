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
	return {"id": id, "name": title, "scene": scene, "health": unit.get("max_health"),
		"damage": unit.get("attack_damage"), "interval": unit.get("attack_interval"),
		"ability": unit.get("ability_description")}
