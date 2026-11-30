extends RefCounted
## Terrain half of battlefield navigation: tile dimensions, height sampling and
## slope blocking. It is sampled cooperatively so the grid does not freeze the
## game, and the finished height field is reused by every obstacle refresh.

const Metadata = preload("res://scripts/metadata.gd")

const TERRAIN_LAYER := 1 << 1
const CELL_SIZE := 1.5
const MAX_SLOPE := 0.72
const RAY_TOP := 26.0
const RAY_BOTTOM := -14.0
const BAKE_CHUNK_CELLS := 900

var columns := 0
var rows := 0
var size := 0
var origin := Vector2.ZERO
var cell_size := CELL_SIZE
var height := PackedFloat32Array()
var terrain_blocked := PackedByteArray()

func prepare(gameplay_root: Node3D, half: float) -> bool:
	if gameplay_root == null or _tag_terrain_bodies(gameplay_root) <= 0:
		return false
	columns = ceili((half * 2.0) / CELL_SIZE)
	rows = columns
	origin = Vector2(-half, -half)
	size = columns * rows
	height.resize(size)
	height.fill(NAN)
	terrain_blocked.resize(size)
	terrain_blocked.fill(0)
	return true

## Samples the baked terrain collision in frame-sized chunks. The old bake
## issued every ray in one frame and stalled the web preview.
func bake_heights(space: PhysicsDirectSpaceState3D, tree: SceneTree) -> bool:
	if space == null:
		return false
	var query := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, TERRAIN_LAYER)
	query.collide_with_areas = false
	var valid := 0
	var pending := 0
	for row in rows:
		for column in columns:
			var world_x := origin.x + (column + 0.5) * CELL_SIZE
			var world_z := origin.y + (row + 0.5) * CELL_SIZE
			query.from = Vector3(world_x, RAY_TOP, world_z)
			query.to = Vector3(world_x, RAY_BOTTOM, world_z)
			var hit := space.intersect_ray(query)
			if not hit.is_empty():
				height[index(Vector2i(column, row))] = hit.position.y
				valid += 1
			pending += 1
			if pending >= BAKE_CHUNK_CELLS:
				pending = 0
				await tree.physics_frame
	return valid >= 100

func finish() -> void:
	for row in rows:
		for column in columns:
			var id := Vector2i(column, row)
			var cell := index(id)
			if is_nan(height[cell]):
				terrain_blocked[cell] = 1
				continue
			for offset in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var neighbour: Vector2i = id + offset
				if not in_bounds(neighbour):
					continue
				var other := height[index(neighbour)]
				if not is_nan(other) and absf(other - height[cell]) / CELL_SIZE > MAX_SLOPE:
					terrain_blocked[cell] = 1
					break

## Bilinear height sample used by locomotion and flight clearance.
func height_at(world: Vector3) -> float:
	if size == 0:
		return world.y
	var fx := (world.x - origin.x) / CELL_SIZE - 0.5
	var fz := (world.z - origin.y) / CELL_SIZE - 0.5
	var x0 := clampi(floori(fx), 0, columns - 1)
	var z0 := clampi(floori(fz), 0, rows - 1)
	var x1 := mini(x0 + 1, columns - 1)
	var z1 := mini(z0 + 1, rows - 1)
	var tx := clampf(fx - x0, 0.0, 1.0)
	var tz := clampf(fz - z0, 0.0, 1.0)
	var h00 := height[index(Vector2i(x0, z0))]
	var h10 := height[index(Vector2i(x1, z0))]
	var h01 := height[index(Vector2i(x0, z1))]
	var h11 := height[index(Vector2i(x1, z1))]
	if is_nan(h00) or is_nan(h10) or is_nan(h01) or is_nan(h11):
		return world.y
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

func world_to_cell(world: Vector3) -> Vector2i:
	return Vector2i(
		floori((world.x - origin.x) / CELL_SIZE),
		floori((world.z - origin.y) / CELL_SIZE))

func cell_center(id: Vector2i) -> Vector3:
	var x := origin.x + (id.x + 0.5) * CELL_SIZE
	var z := origin.y + (id.y + 0.5) * CELL_SIZE
	return Vector3(x, height_at(Vector3(x, 0.0, z)), z)

func cell_from_index(value: int) -> Vector2i:
	return Vector2i(value % columns, value / columns)

func index(id: Vector2i) -> int:
	return id.y * columns + id.x

func in_bounds(id: Vector2i) -> bool:
	return id.x >= 0 and id.y >= 0 and id.x < columns and id.y < rows

func is_open(index_value: int) -> bool:
	return terrain_blocked[index_value] == 0 and not is_nan(height[index_value])

func _tag_terrain_bodies(gameplay_root: Node3D) -> int:
	var bodies := 0
	for node in gameplay_root.find_children("*", "StaticBody3D", true, false):
		var body := node as StaticBody3D
		if not _is_under_terrain(body, gameplay_root):
			continue
		body.collision_layer = TERRAIN_LAYER
		body.collision_mask = 0
		bodies += 1
	return bodies

func _is_under_terrain(node: Node, gameplay_root: Node3D) -> bool:
	var pending := node
	while pending != null and pending != gameplay_root:
		if pending.get_meta(Metadata.PICKING_TERRAIN, false):
			return true
		pending = pending.get_parent()
	return false
