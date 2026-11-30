extends "res://scripts/tools/moon_kit.gd"
## Bake the open lunar battlefield and its invisible attack lanes as one
## self-contained scene:
## godot --headless --path . --script res://scripts/tools/build_battlefield.gd
## Everything is assembled and packed in memory; no intermediate source scene
## or hand-written .tscn text is needed.

const DIRECTOR_SCRIPT := "res://scripts/components/battlefield_director.gd"

func _initialize() -> void:
	rng.seed = TerrainStyle.SEED
	dark = TerrainStyle.DARK_MATERIAL
	amber = TerrainStyle.AMBER_MATERIAL
	stone = TerrainStyle.STONE_MATERIAL
	crystal = TerrainStyle.CRYSTAL_MATERIAL
	var placements := Layout.outpost_layout()
	if not placements.get("valid", false):
		fail("Could not read outpost layout; run the outpost builders first.")
		return
	for data in placements.equipment.values():
		_equipment_clearings.append(data.position)
	setup_terrain()
	# Old merged terrain files must not survive a rebuild that changes their
	# count or grouping.
	transaction().prune("res://resources/moon")
	var surface := create_surface()
	save_scene(surface, "res://scenes/moon_surface_expanded.tscn")
	var battlefield := build_battlefield()
	save_scene(battlefield, "res://scenes/battlefield.tscn")
	if not commit():
		return
	print("Baked open battlefield: %d lanes, %.1f unit spawn radius." % [Layout.ATTACK_LANE_COUNT, Layout.SPAWN_RADIUS])
	quit()

func build_battlefield() -> Node3D:
	var root := Node3D.new()
	root.name = "Battlefield"
	var lanes := Node3D.new()
	lanes.name = "AttackLanes"
	attach(root, lanes, "AttackLanes")
	for index in Layout.ATTACK_LANE_COUNT:
		var route: PackedVector3Array = _lanes[index]
		var lane := Node3D.new()
		lane.name = "AttackLane%02d" % index
		lane.add_to_group("enemy_approaches", true)
		attach(lanes, lane, lane.name)
		var path := Path3D.new()
		var curve := Curve3D.new()
		for point in route:
			curve.add_point(point)
		path.curve = curve
		attach(lane, path, "EnemyPath")
		var spawn := Marker3D.new()
		spawn.position = route[0]
		attach(lane, spawn, "EnemySpawn")
		var arrival := Marker3D.new()
		arrival.position = route[route.size() - 1]
		attach(lane, arrival, "Arrival")
	var director := Node.new()
	director.set_script(load(DIRECTOR_SCRIPT))
	attach(root, director, "WaveDirector")
	return root
