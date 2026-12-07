extends Node3D
## Runtime navigation facade shared by every enemy type.
##
## Terrain sampling lives in navigation_terrain.gd, obstacle connectivity and
## route/blocker logic in navigation_graph.gd, and visible geometry in
## geometry_utils.gd. This node owns the scene lifecycle, obstacle discovery and
## the small public API used by locomotion and construction.

const Layout = preload("res://scripts/world_layout.gd")
const Metadata = preload("res://scripts/metadata.gd")
const Geometry = preload("res://scripts/geometry_utils.gd")
const NavigationTerrain = preload("res://scripts/components/navigation_terrain.gd")
const NavigationGraph = preload("res://scripts/components/navigation_graph.gd")

const NAV_GROUP := &"battlefield_navigation"
const HABITAT_GROUP := &"habitat"
const ENEMY_GROUP := &"enemies"
const ENEMY_MODEL_GROUP := &"enemy_models"
const COMBAT_UNIT_GROUP := &"combat_units"
const IGNORE_GROUP := &"navigation_ignore"
const OBSTACLE_GROUPS := [&"navigation_obstacles", &"defensive_build_sites", &"structures", &"defenses"]
const EXCLUDED_GROUPS := [ENEMY_GROUP, ENEMY_MODEL_GROUP, COMBAT_UNIT_GROUP, IGNORE_GROUP]

const OBSTACLE_LAYER := 1 << 0
const RAY_TOP := 26.0
const REFRESH_INTERVAL := 0.6
const START_RETRIES := 20

var _gameplay_root: Node3D
var _habitat: Node3D
var _terrain: NavigationTerrain
var _graph: NavigationGraph
var _blocker_cells: Dictionary = {}
var _enemy_rids: Array[RID] = []
var _initialized := false
var _initializing := false
var _retries := 0
var _scan_timer := REFRESH_INTERVAL
var _retry_timer := 0.0
var _signature := ""
var _size := 0
var _columns := 0
var _rows := 0
var _origin := Vector2.ZERO

func _ready() -> void:
	add_to_group(NAV_GROUP)
	call_deferred("_initialize_async")

func is_initialized() -> bool:
	return _initialized

func get_version() -> int:
	return _graph.version if _graph != null else 0

## Lets a build system ask for an immediate refresh after placing or removing a
## defense instead of waiting for the next periodic obstacle scan.
func notify_environment_changed() -> void:
	if _initialized:
		_refresh_obstacles()

func get_habitat() -> Node3D:
	return _valid_habitat()

## Returns a route for one actor. Flying actors ignore the ground graph and fly
## straight to an attack point outside the habitat; ground actors either reach
## the habitat or receive the structure that blocks them.
func request_route(from: Vector3, flying: bool) -> Dictionary:
	if not _initialized:
		return _empty_route(null)
	var habitat := _valid_habitat()
	if flying:
		var point := _habitat_attack_point(from, 2.2)
		var flight := PackedVector3Array([point])
		return {"path": flight, "attack_target": habitat, "blocked": false, "destination": point}
	return _graph.route(from, habitat)

## Terrain height used for ground movement and flight clearance. The cached
## bilinear sample avoids a physics query per actor per frame.
func height_at(world: Vector3) -> float:
	return _terrain.height_at(world) if _terrain != null else world.y

func is_walkable_at(world: Vector3) -> bool:
	if not _initialized:
		return true
	return _graph.is_walkable_at(world)

## Altitude that clears walls along the flight route, so flyers visibly pass
## over fortifications rather than through them.
func flight_height(world: Vector3, hover: float, exclude_rids: Array[RID]) -> float:
	var ground := height_at(world)
	var space := get_world_3d().direct_space_state
	if space != null:
		var query := PhysicsRayQueryParameters3D.create(
			Vector3(world.x, RAY_TOP * 2.0, world.z), Vector3(world.x, ground - 0.5, world.z), OBSTACLE_LAYER)
		query.exclude = _enemy_rids + exclude_rids
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and hit.position.y > ground:
			return maxf(ground, hit.position.y) + maxf(hover, 0.4)
	return ground + hover

## Horizontal distance from a point to the visible footprint of a structure.
func distance_to_structure(node: Node3D, world: Vector3) -> float:
	return Geometry.structure_distance(node, world)

func _process(delta: float) -> void:
	if not _initialized:
		_retry_timer -= delta
		if _retry_timer <= 0.0 and not _initializing and _retries < START_RETRIES:
			_retry_timer = 0.25
			_retries += 1
			_initialize_async()
		return
	_scan_timer -= delta
	if _scan_timer > 0.0:
		return
	_scan_timer = REFRESH_INTERVAL
	var current := _signature_for(_collect_obstacle_roots())
	if current != _signature:
		_refresh_obstacles()

func _initialize_async() -> void:
	if _initialized or _initializing:
		return
	_initializing = true
	await get_tree().physics_frame
	_gameplay_root = _find_gameplay_root()
	_habitat = _find_habitat()
	_terrain = NavigationTerrain.new()
	if _terrain.prepare(_gameplay_root, float(Layout.BATTLEFIELD_RADIUS)):
		var sampled := await _terrain.bake_heights(get_world_3d().direct_space_state, get_tree())
		if sampled:
			_terrain.finish()
			_graph = NavigationGraph.new(_terrain)
			_graph.setup()
			_sync_dimensions()
			_refresh_obstacles()
			_initialized = true
			print("Battlefield navigation ready: %dx%d cells, %d regions." % [_columns, _rows, _graph.goal_by_component.size()])
		else:
			push_warning("Battlefield navigation is waiting for terrain collision to become available.")
	else:
		push_warning("Battlefield navigation is waiting for terrain collision to become available.")
	_initializing = false

func _sync_dimensions() -> void:
	_columns = _terrain.columns
	_rows = _terrain.rows
	_size = _terrain.size
	_origin = _terrain.origin
	_blocker_cells = _graph.blocker_cells

func _find_gameplay_root() -> Node3D:
	var node: Node = self
	while node.get_parent() != null and node.get_parent() != get_tree().root:
		node = node.get_parent()
	return node as Node3D

func _find_habitat() -> Node3D:
	var grouped := get_tree().get_first_node_in_group(HABITAT_GROUP) as Node3D
	if grouped != null:
		return grouped
	for node in get_tree().get_nodes_in_group("habitat_entrances"):
		if node is Node3D:
			var parent := (node as Node3D).get_parent() as Node3D
			if parent != null:
				return parent
	for node in _gameplay_root.find_children("*", "Node3D", true, false):
		if Metadata.display_name(node) == "Habitat Core":
			return node as Node3D
	return _gameplay_root

func _collect_enemy_rids() -> void:
	_enemy_rids.clear()
	var seen := {}
	for group in [ENEMY_GROUP, COMBAT_UNIT_GROUP]:
		for node in get_tree().get_nodes_in_group(group):
			if seen.has(node.get_instance_id()):
				continue
			seen[node.get_instance_id()] = true
			Geometry.collect_collision_rids(node, _enemy_rids, {})

func _collect_obstacle_roots() -> Array[Node3D]:
	var result: Array[Node3D] = []
	if _gameplay_root == null:
		return result
	for child in _gameplay_root.get_children():
		_collect_obstacle_branch(child, result)
	return result

func _collect_obstacle_branch(node: Node, result: Array[Node3D]) -> void:
	if node is Node3D and _is_obstacle_candidate(node):
		result.append(node)
		return
	if _is_excluded(node):
		return
	for child in node.get_children():
		_collect_obstacle_branch(child, result)

func _is_obstacle_candidate(node: Node3D) -> bool:
	if _is_excluded(node):
		return false
	if Metadata.has_display_name(node):
		return true
	for group in OBSTACLE_GROUPS:
		if node.is_in_group(group):
			return true
	return false

func _is_excluded(node: Node) -> bool:
	if node == self:
		return true
	for group in EXCLUDED_GROUPS:
		if node.is_in_group(group):
			return true
	return false

func _signature_for(roots: Array[Node3D]) -> String:
	var parts := PackedStringArray()
	for node in roots:
		if is_instance_valid(node):
			parts.append("%s|%s|%d|%d" % [
				node.get_path(), var_to_str(node.global_transform),
				node.find_children("*", "MeshInstance3D", true, false).size(),
				node.find_children("*", "StaticBody3D", true, false).size()])
	return "".join(parts)

func _refresh_obstacles() -> void:
	if _graph == null:
		return
	_collect_enemy_rids()
	var roots := _collect_obstacle_roots()
	_signature = _signature_for(roots)
	_graph.refresh(roots, _valid_habitat(), _enemy_rids, get_world_3d().direct_space_state)

func _valid_habitat() -> Node3D:
	if _habitat != null and is_instance_valid(_habitat) and _habitat.is_inside_tree():
		return _habitat
	return null

func _habitat_attack_point(from: Vector3, clearance: float) -> Vector3:
	if _habitat == null or not is_instance_valid(_habitat) or not _habitat.is_inside_tree():
		return from
	var box := Geometry.node_aabb(_habitat)
	var centre := Vector3((box.position.x + box.end.x) * 0.5, 0.0, (box.position.z + box.end.z) * 0.5)
	var direction := Vector3(from.x - centre.x, 0.0, from.z - centre.z)
	if direction.length_squared() < 0.001:
		direction = Vector3.FORWARD
	direction = direction.normalized()
	var x := clampf(centre.x + direction.x * (box.size.x * 0.5 + clearance), box.position.x, box.end.x)
	var z := clampf(centre.z + direction.z * (box.size.z * 0.5 + clearance), box.position.z, box.end.z)
	x = centre.x + direction.x * (absf(x - centre.x) + clearance)
	z = centre.z + direction.z * (absf(z - centre.z) + clearance)
	var point := Vector3(x, 0.0, z)
	point.y = height_at(point)
	return point

func _empty_route(blocker: Node) -> Dictionary:
	return {"path": PackedVector3Array(), "attack_target": blocker, "blocked": true, "destination": Vector3.ZERO}

static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Geometry.flat_distance(a, b)

func path_to_point(from: Vector3, destination: Vector3, flying: bool) -> PackedVector3Array:
	if not _initialized:
		return PackedVector3Array()
	if flying:
		return PackedVector3Array([destination])
	return _graph.path_to_point(from, destination)
