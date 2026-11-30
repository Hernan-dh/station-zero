extends Node
## Sends enemy waves from spawn markers around the battlefield. Each enemy then
## finds its own dynamic route through the shared navigation grid, so arrivals
## come from any direction instead of following a fixed spline.

const MireBruteScene = preload("res://scenes/mire_brute.tscn")
const StormMantisScene = preload("res://scenes/storm_mantis.tscn")
const ENEMY_GROUP := &"enemies"

@export var wave_size := 6
@export var max_alive := 18
@export var wave_interval := 24.0
@export var first_wave_delay := 3.0
@export_range(0.0, 1.0) var mire_brute_chance := 0.62
@export var mire_brute_speed := Vector2(2.1, 3.3)
@export var storm_mantis_speed := Vector2(3.2, 4.8)

var _lanes: Array[Node3D] = []
var _timer := 0.0
var _counter := 0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	var lanes_root := get_parent().get_node_or_null("AttackLanes")
	if lanes_root != null:
		for child in lanes_root.get_children():
			if child is Node3D and str(child.name).begins_with("AttackLane"):
				_lanes.append(child)
	_rng.seed = hash(get_path())
	_timer = first_wave_delay

func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = wave_interval
	_spawn_wave()

func _spawn_wave() -> void:
	var alive := get_tree().get_nodes_in_group(ENEMY_GROUP).size()
	var count := clampi(max_alive - alive, 0, wave_size)
	if count <= 0:
		return
	var free_lanes: Array[Node3D] = []
	for lane in _lanes:
		if not _lane_occupied(lane):
			free_lanes.append(lane)
	for i in count:
		if free_lanes.is_empty():
			return
		var lane: Node3D = free_lanes.pop_at(_rng.randi_range(0, free_lanes.size() - 1))
		_spawn_enemy(lane)

func _lane_occupied(lane: Node3D) -> bool:
	for child in lane.get_children():
		if child.is_in_group(ENEMY_GROUP):
			return true
	return false

func _spawn_enemy(lane: Node3D) -> void:
	var mantis := _rng.randf() > mire_brute_chance
	var enemy := (StormMantisScene if mantis else MireBruteScene).instantiate() as Node3D
	_counter += 1
	enemy.name = ("StormMantisWave%03d" if mantis else "MireBruteWave%03d") % _counter
	if mantis:
		enemy.set("travel_speed", _rng.randf_range(storm_mantis_speed.x, storm_mantis_speed.y))
	else:
		enemy.set("travel_speed", _rng.randf_range(mire_brute_speed.x, mire_brute_speed.y))
	var spawn := lane.get_node_or_null("EnemySpawn") as Node3D
	lane.add_child(enemy)
	enemy.global_position = spawn.global_position if spawn != null else lane.global_position
