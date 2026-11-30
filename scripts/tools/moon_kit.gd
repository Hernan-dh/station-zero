extends "res://scripts/tools/build_kit.gd"
## Moon terrain, battlefield props and invisible attack lanes shared by the
## environment generator. No output is produced here; build_battlefield.gd
## assembles and saves it.

const Layout = preload("res://scripts/world_layout.gd")
const TerrainStyle = preload("res://scripts/terrain_style.gd")
var noise := FastNoiseLite.new()
var broad_noise := FastNoiseLite.new()
var medium_noise := FastNoiseLite.new()
var stone: StandardMaterial3D
var crystal: StandardMaterial3D
var _slab_cache := {}
var _rock_cache := {}
var _lanes: Array[PackedVector3Array] = []
var _equipment_clearings: Array[Vector3] = []

## Terrain winding is inverted relative to the solid model kit so the visible
## upper faces point up. The calls below pass their edge pairs in ribbon order.
func triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color := Color.WHITE) -> void:
	st.set_color(color)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(b)

func setup_terrain() -> void:
	noise.seed = TerrainStyle.NOISE_SEED
	noise.frequency = TerrainStyle.NOISE_FREQUENCY
	noise.fractal_octaves = 4
	broad_noise.seed = TerrainStyle.BROAD_NOISE_SEED
	broad_noise.frequency = TerrainStyle.BROAD_NOISE_FREQUENCY
	broad_noise.fractal_octaves = 2
	medium_noise.seed = TerrainStyle.MEDIUM_NOISE_SEED
	medium_noise.frequency = TerrainStyle.MEDIUM_NOISE_FREQUENCY
	medium_noise.fractal_octaves = 3
	_lanes = build_lane_routes()

func distance_to_route(p: Vector3, route: PackedVector3Array) -> float:
	var result := INF
	for i in range(route.size() - 1):
		var a: Vector3 = route[i]
		var b: Vector3 = route[i + 1]
		a.y = 0
		b.y = 0
		result = minf(result, p.distance_to(Geometry3D.get_closest_point_to_segment(p, a, b)))
	return result

func lane_distance(p: Vector3) -> float:
	var result := INF
	for route in _lanes:
		result = minf(result, distance_to_route(p, route))
	return result

func construction_distance(p: Vector3) -> float:
	var result := INF
	for clearing in Layout.CONSTRUCTION_CLEARINGS:
		result = minf(result, Vector2(p.x - clearing.x, p.z - clearing.z).length())
	return result

func height_at(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var clearing := 1.0 - smoothstep(TerrainStyle.CLEARING_START, TerrainStyle.CLEARING_END, p.length())
	for zone in Layout.CONSTRUCTION_CLEARINGS:
		clearing = maxf(clearing, 1.0 - smoothstep(TerrainStyle.CONSTRUCTION_CLEARING_START, TerrainStyle.CONSTRUCTION_CLEARING_END, Vector2(x - zone.x, z - zone.z).length()))
	var hills := TerrainStyle.BASE_HEIGHT + noise.get_noise_2d(x, z) * TerrainStyle.NOISE_AMPLITUDE
	hills += broad_noise.get_noise_2d(x, z) * TerrainStyle.BROAD_NOISE_AMPLITUDE
	hills += medium_noise.get_noise_2d(x, z) * TerrainStyle.MEDIUM_NOISE_AMPLITUDE
	# Broken escarpments and ridges give the battlefield readable cover.
	hills += TerrainStyle.ESCARPMENT_HEIGHT * exp(-pow((x - TerrainStyle.ESCARPMENT_CENTER.x) / TerrainStyle.ESCARPMENT_WIDTH, 2)) * exp(-pow((z - TerrainStyle.ESCARPMENT_CENTER.y) / TerrainStyle.ESCARPMENT_LENGTH, 2))
	hills += TerrainStyle.SOUTH_RIDGE_HEIGHT * exp(-pow((z - TerrainStyle.SOUTH_RIDGE_CENTER.y) / TerrainStyle.SOUTH_RIDGE_WIDTH, 2))
	# Bowl floors and ejecta rims are part of the continuous terrain.
	for impact: Vector3 in TerrainStyle.CRATERS:
		var d: float = Vector2(x - impact.x, z - impact.z).length() / impact.y
		var bowl := -TerrainStyle.BOWL_DEPTH * (1.0 - smoothstep(TerrainStyle.BOWL_START, TerrainStyle.BOWL_END, d))
		var rim := TerrainStyle.BOWL_RIM_HEIGHT * exp(-pow((d - TerrainStyle.BOWL_RIM_CENTER) / TerrainStyle.BOWL_RIM_WIDTH, 2))
		hills += bowl + rim
	return lerpf(hills, TerrainStyle.GROUND_LEVEL, clearing)

## Invisible routes run from the outer shelf toward the outpost. Only enemy
## movement uses them; no road ribbon, guides or site pads are generated.
func build_lane_routes() -> Array[PackedVector3Array]:
	var result: Array[PackedVector3Array] = []
	var radii := [Layout.SPAWN_RADIUS, 56.0, 48.0, Layout.ATTACK_LANE_MID_RADIUS, 33.0, Layout.ATTACK_LANE_INNER_RADIUS, 16.0, Layout.ATTACK_LANE_ARRIVAL_RADIUS]
	for index in Layout.ATTACK_LANE_COUNT:
		var base_angle := Layout.lane_angle(index)
		var meander := sin(base_angle * 2.7 + 0.9) * Layout.ATTACK_LANE_WANDER
		var points: Array[Vector3] = []
		for radius in radii:
			var t := 1.0 - float(radius) / Layout.SPAWN_RADIUS
			var angle := base_angle + meander * sin(t * PI)
			var x := cos(angle) * float(radius)
			var z := sin(angle) * float(radius)
			points.append(Vector3(x, height_at(x, z) + 0.14, z))
		var curve := Curve3D.new()
		curve.bake_interval = 1.0
		for i in points.size():
			var tangent: Vector3 = (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized()
			var handle := 1.4 if i > 0 and i < points.size() - 1 else 0.0
			curve.add_point(points[i], -tangent * handle, tangent * handle)
		result.append(curve.get_baked_points())
	return result

func obstacle_blocked(p: Vector3, radius: float) -> bool:
	if lane_distance(p) < TerrainStyle.LANE_CLEARANCE + radius:
		return true
	if construction_distance(p) < TerrainStyle.CONSTRUCTION_OBSTACLE_CLEARANCE + radius:
		return true
	return Vector2(p.x, p.z).length() < TerrainStyle.OUTPOST_OBSTACLE_CLEARANCE + radius

func clear_of_lanes(p: Vector3, radius: float) -> bool:
	return not obstacle_blocked(p, radius)

func create_surface() -> Node3D:
	var surface := Node3D.new()
	surface.name = "MoonSurface"
	surface.set_meta(Metadata.PICKING_TERRAIN, true)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var skirt := SurfaceTool.new()
	skirt.begin(Mesh.PRIMITIVE_TRIANGLES)
	skirt.set_smooth_group(-1)
	# One continuous jittered grid covers the whole battlefield shelf. The
	# original central plateau keeps its tint and fractured rim, now surrounded
	# by several times more open ground.
	var rect := TerrainStyle.EXPANDED_GROUND_RECT
	var columns := rect.size.x + 1
	var rows := rect.size.y + 1
	var grid: Array[Vector3] = []
	grid.resize(columns * rows)
	for row in rows:
		for column in columns:
			var px := float(rect.position.x + column)
			var pz := float(rect.position.y + row)
			if column > 0 and column < columns - 1 and row > 0 and row < rows - 1:
				px += rng.randf_range(-TerrainStyle.GRID_JITTER, TerrainStyle.GRID_JITTER)
				pz += rng.randf_range(-TerrainStyle.GRID_JITTER, TerrainStyle.GRID_JITTER)
			grid[row * columns + column] = Vector3(px, height_at(px, pz), pz)
	for row in rows - 1:
		for column in columns - 1:
			var cx := float(rect.position.x + column) + 0.5
			var cz := float(rect.position.y + row) + 0.5
			if not expanded_shelf(cx, cz):
				continue
			var a := grid[row * columns + column]
			var b := grid[row * columns + column + 1]
			var c := grid[(row + 1) * columns + column]
			var d := grid[(row + 1) * columns + column + 1]
			var tint := TerrainStyle.SHELF_COLOR.lerp(TerrainStyle.SHELF_LIGHT_COLOR, rng.randf_range(TerrainStyle.SHELF_TINT_START, TerrainStyle.SHELF_TINT_END))
			triangle(st, a, c, b, tint)
			triangle(st, b, c, d, tint.darkened(rng.randf_range(0.0, TerrainStyle.SHELF_DARKEN)))
			if not expanded_shelf(cx - 1.0, cz):
				shelf_wall(skirt, a, c)
			if not expanded_shelf(cx + 1.0, cz):
				shelf_wall(skirt, d, b)
			if not expanded_shelf(cx, cz - 1.0):
				shelf_wall(skirt, b, a)
			if not expanded_shelf(cx, cz + 1.0):
				shelf_wall(skirt, c, d)
	st.generate_normals()
	skirt.generate_normals()
	var bedrock := material(Color.WHITE)
	bedrock.vertex_color_use_as_albedo = true
	mesh_node(surface, "ExposedShelfStrata", skirt.commit(), Vector3.ZERO, bedrock)
	var ground_mat := load("res://resources/moon/regolith_material.tres")
	mesh_node(surface, "FacetedRegolith", st.commit(), Vector3.ZERO, ground_mat)
	var boulder := slab_mesh(TerrainStyle.SLAB_SEED)
	# Sheltering stacks of fractured sediment, with broad tops and exposed strata.
	for i in TerrainStyle.LANDMARKS.size():
		var p: Vector3 = TerrainStyle.LANDMARKS[i]
		var size := Vector3(TerrainStyle.ESCARPMENT_TERRACE_WIDTH, p.y * TerrainStyle.ESCARPMENT_HEIGHT_FACTOR, TerrainStyle.ESCARPMENT_DEPTH)
		if obstacle_blocked(p, maxf(size.x, size.z) * 0.55):
			continue
		p.y = height_at(p.x, p.z) + TerrainStyle.ESCARPMENT_OFFSET
		terrace(surface, "Escarpment%02d" % i, p, size, TerrainStyle.ESCARPMENT_LAYERS)
	build_arch(surface, Vector3(TerrainStyle.ARCH_BASE_XZ.x, height_at(TerrainStyle.ARCH_BASE_XZ.x, TerrainStyle.ARCH_BASE_XZ.y), TerrainStyle.ARCH_BASE_XZ.y))
	for impact in TerrainStyle.CRATERS:
		for j in TerrainStyle.CRATER_RIM_COUNT:
			var angle := j * TAU / TerrainStyle.CRATER_RIM_COUNT
			var p := Vector3(impact.x + cos(angle) * impact.y, 0, impact.z + sin(angle) * impact.y)
			if obstacle_blocked(p, 0.8):
				continue
			p.y = height_at(p.x, p.z) + TerrainStyle.CRATER_RIM_HEIGHT_OFFSET
			var slab := mesh_node(surface, "CraterRim%d_%d" % [int(impact.x), j], slab_mesh(j + TerrainStyle.CRATER_SLAB_SEED), p, stone)
			slab.scale = Vector3(TerrainStyle.CRATER_RIM_SCALE.x, rng.randf_range(TerrainStyle.CRATER_RIM_SCALE.y, TerrainStyle.CRATER_RIM_MAX_Y), TerrainStyle.CRATER_RIM_SCALE.z)
			slab.rotation.y = -angle + PI / 2
	for i in TerrainStyle.SCREE_COUNT:
		var p := Vector3(rng.randf_range(TerrainStyle.SCREE_RECT.position.x, TerrainStyle.SCREE_RECT.end.x), 0, rng.randf_range(TerrainStyle.SCREE_RECT.position.y, TerrainStyle.SCREE_RECT.end.y))
		if not inside_shelf(p.x, p.z, TerrainStyle.SHELF_INSET) or obstacle_blocked(p, 0.7):
			continue
		p.y = height_at(p.x, p.z) + TerrainStyle.SCREE_Y_OFFSET
		var rock := mesh_node(surface, "Scree%03d" % i, boulder, p, stone)
		var scale := rng.randf_range(TerrainStyle.SCREE_MIN_SCALE, TerrainStyle.SCREE_MAX_SCALE)
		rock.scale = Vector3(scale * TerrainStyle.SCREE_SCALE_X, scale, scale)
		rock.rotation.y = rng.randf() * TAU
	var shard := rock_mesh(true)
	for i in TerrainStyle.ROCK_CLUSTERS.size():
		var cluster: Vector3 = TerrainStyle.ROCK_CLUSTERS[i]
		for j in TerrainStyle.ROCK_CLUSTER_COUNT:
			var angle := rng.randf() * TAU
			var radius := rng.randf_range(0.0, TerrainStyle.ROCK_CLUSTER_RADIUS)
			var p := cluster + Vector3(cos(angle) * radius, 0, sin(angle) * radius)
			if not expanded_shelf(p.x, p.z) or obstacle_blocked(p, 1.0):
				continue
			p.y = height_at(p.x, p.z) + TerrainStyle.SCREE_Y_OFFSET
			var rock := mesh_node(surface, "ClusterRock%02d_%02d" % [i, j], boulder, p, stone)
			var scale := rng.randf_range(TerrainStyle.ROCK_CLUSTER_SCALE_MIN, TerrainStyle.ROCK_CLUSTER_SCALE_MAX)
			rock.scale = Vector3(scale * TerrainStyle.SCREE_SCALE_X, scale, scale)
			rock.rotation.y = rng.randf() * TAU
	for i in TerrainStyle.CRYSTAL_COLONIES.size():
		var colony: Vector3 = TerrainStyle.CRYSTAL_COLONIES[i]
		if obstacle_blocked(colony, 2.0):
			continue
		var glow := OmniLight3D.new()
		glow.position = colony + Vector3(0, height_at(colony.x, colony.z) + TerrainStyle.CRYSTAL_LIGHT_HEIGHT, 0)
		glow.light_color = TerrainStyle.CRYSTAL_LIGHT_COLOR
		glow.light_energy = TerrainStyle.CRYSTAL_LIGHT_ENERGY
		glow.omni_range = TerrainStyle.CRYSTAL_LIGHT_RANGE
		attach(surface, glow, "CrystalLight%d" % i)
		for j in TerrainStyle.CRYSTAL_COUNT:
			var p: Vector3 = colony + Vector3(rng.randf_range(-TerrainStyle.CRYSTAL_OFFSET.x, TerrainStyle.CRYSTAL_OFFSET.x), 0, rng.randf_range(-TerrainStyle.CRYSTAL_OFFSET.y, TerrainStyle.CRYSTAL_OFFSET.y))
			p.y = height_at(p.x, p.z) + TerrainStyle.CRYSTAL_Y_OFFSET
			var node := mesh_node(surface, "LumenCrystal%d_%d" % [i, j], shard, p, crystal)
			node.scale = Vector3(TerrainStyle.CRYSTAL_SCALE.x, rng.randf_range(TerrainStyle.CRYSTAL_SCALE.y, TerrainStyle.CRYSTAL_MAX_Y), TerrainStyle.CRYSTAL_SCALE.z)
			node.rotation = Vector3(rng.randf_range(-TerrainStyle.CRYSTAL_ROTATION.x, TerrainStyle.CRYSTAL_ROTATION.x), rng.randf() * TAU, TerrainStyle.CRYSTAL_ROTATION.z)
	# Shallow foundation slabs anchor the original buildings in the regolith.
	box(surface, "HabitatFoundation", TerrainStyle.HABITAT_FOUNDATION_POSITION, TerrainStyle.HABITAT_FOUNDATION_SIZE, dark)
	# Small staging clusters mark the open construction clearings without
	# defining sockets or restricting where the player can build.
	for i in Layout.CONSTRUCTION_CLEARINGS.size():
		var zone: Vector3 = Layout.CONSTRUCTION_CLEARINGS[i]
		var best := Vector3.ZERO
		var best_clearance := -INF
		for step in 12:
			var angle := step * TAU / 12.0
			var candidate := zone + Vector3(cos(angle), 0, sin(angle)) * (TerrainStyle.CONSTRUCTION_CLEARING_END * 0.55)
			var clearance := lane_distance(candidate)
			if clearance > best_clearance:
				best_clearance = clearance
				best = candidate
		best.y = height_at(best.x, best.z)
		box(surface, "ConstructionCrate%02dA" % i, best + Vector3(0, 0.28, 0), Vector3(1.15, 0.55, 0.85), deck)
		box(surface, "ConstructionCrate%02dB" % i, best + Vector3(0.9, 0.2, 0.35), Vector3(0.7, 0.4, 0.65), dark)
		box(surface, "ConstructionCrate%02dLid" % i, best + Vector3(0.9, 0.43, 0.35), Vector3(0.74, 0.06, 0.69), amber)
		cylinder(surface, "ConstructionMarker%02d" % i, best + Vector3(-0.9, 0.45, 0.15), 0.06, 0.1, 0.9, dark, 6)
		box(surface, "ConstructionMarkerLight%02d" % i, best + Vector3(-0.9, 0.92, 0.15), Vector3(0.16, 0.08, 0.16), amber)
	var landscape := build_outer_landscape()
	surface.add_child(landscape, true)
	merge_static_terrain(surface)
	return surface

func rock_mesh(pointed: bool) -> ArrayMesh:
	if _rock_cache.has(pointed):
		return _rock_cache[pointed]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var n := TerrainStyle.ROCK_POINTED_SEGMENTS if pointed else TerrainStyle.ROCK_ROUND_SEGMENTS
	for i in n:
		var a := float(i) * TAU / n
		var b := float(i + 1) * TAU / n
		var p := Vector3(cos(a), 0, sin(a))
		var q := Vector3(cos(b), 0, sin(b))
		var u := Vector3(cos(a) * TerrainStyle.ROCK_SIDE_SCALE + TerrainStyle.ROCK_SIDE_OFFSET.x, TerrainStyle.ROCK_SIDE_OFFSET.y, sin(a) * TerrainStyle.ROCK_SIDE_SCALE)
		var v := Vector3(cos(b) * TerrainStyle.ROCK_SIDE_SCALE + TerrainStyle.ROCK_SIDE_OFFSET.x, TerrainStyle.ROCK_SIDE_OFFSET.y, sin(b) * TerrainStyle.ROCK_SIDE_SCALE)
		var tip := Vector3(TerrainStyle.ROCK_TIP.x, TerrainStyle.ROCK_TIP.y if pointed else TerrainStyle.ROCK_ROUND_TIP_Y, TerrainStyle.ROCK_TIP.z)
		var facet := Color.WHITE.lerp(TerrainStyle.ROCK_FACET_COLOR, float(i % 3) * 0.3)
		triangle(st, p, u, q, facet.darkened(TerrainStyle.ROCK_FACET_DARKEN))
		triangle(st, q, u, v, facet)
		triangle(st, u, tip, v, facet.lightened(TerrainStyle.ROCK_FACET_LIGHTEN))
	st.generate_normals()
	_rock_cache[pointed] = st.commit()
	return _rock_cache[pointed]

## A fractured, flat-topped slab. The shared silhouette makes stacks read as strata.
func slab_mesh(seed_value: int) -> ArrayMesh:
	if _slab_cache.has(seed_value):
		return _slab_cache[seed_value]
	var local_rng := RandomNumberGenerator.new()
	local_rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var ring: Array[Vector3] = []
	for i in TerrainStyle.SLAB_RING:
		var angle := TAU * i / float(TerrainStyle.SLAB_RING) + PI / 8
		var r := local_rng.randf_range(TerrainStyle.SLAB_RADIUS.x, TerrainStyle.SLAB_RADIUS.y)
		ring.append(Vector3(cos(angle) * r, 0, sin(angle) * r))
	for i in TerrainStyle.SLAB_RING:
		var p := ring[i]
		var q := ring[(i + 1) % TerrainStyle.SLAB_RING]
		var u := p * TerrainStyle.SLAB_TOP_SCALE + TerrainStyle.SLAB_TOP_OFFSET
		var v := q * TerrainStyle.SLAB_TOP_SCALE + TerrainStyle.SLAB_TOP_OFFSET
		triangle(st, p, u, q, Color.WHITE)
		triangle(st, q, u, v, Color.WHITE)
		triangle(st, u, Vector3(0, 1, 0), v, Color.WHITE)
	st.generate_normals()
	_slab_cache[seed_value] = st.commit()
	return _slab_cache[seed_value]

func terrace(parent: Node3D, title: String, base: Vector3, size: Vector3, layers: int) -> void:
	var materials := TerrainStyle.TERRACE_MATERIALS
	for level in layers:
		var taper := 1.0 - float(level) / layers * TerrainStyle.TERRACE_TAPER
		var mesh := slab_mesh(TerrainStyle.TERRACE_SLAB_SEED + level)
		var mat: Material = materials[level % materials.size()]
		var h := size.y / layers
		var slab := mesh_node(parent, title + "Layer%d" % level, mesh, base + Vector3(level * TerrainStyle.TERRACE_SLAB_OFFSET.x, level * h, 0), mat)
		slab.scale = Vector3(size.x * taper, h * TerrainStyle.TERRACE_LAYER_HEIGHT_SCALE, size.z * taper)
		# Individual upright fractures break up the large faces of each stratum.
		for j in TerrainStyle.TERRACE_FRACTURES:
			var a := j * TAU / float(TerrainStyle.TERRACE_FRACTURES)
			var p := base + Vector3(cos(a) * size.x * taper * TerrainStyle.TERRACE_FRACTURE_RADIUS, level * h + TerrainStyle.TERRACE_FRACTURE_INSET, sin(a) * size.z * taper * TerrainStyle.TERRACE_FRACTURE_RADIUS)
			var chip := mesh_node(parent, title + "Fracture%d_%d" % [level, j], mesh, p, mat)
			chip.scale = Vector3(size.x * TerrainStyle.TERRACE_FRACTURE_SCALE.x, h * rng.randf_range(TerrainStyle.TERRACE_FRACTURE_HEIGHT.x, TerrainStyle.TERRACE_FRACTURE_HEIGHT.y), size.z * TerrainStyle.TERRACE_FRACTURE_SCALE.y)
			chip.rotation.y = -a
		if level == 1 and size.y > TerrainStyle.TERRACE_MIN_SEAM_HEIGHT:
			var seam := mesh_node(parent, title + "OchreStratum", mesh, base + TerrainStyle.TERRACE_SEAM_OFFSET + Vector3(0, h, 0), TerrainStyle.SEAM_MATERIAL)
			seam.scale = Vector3(size.x * TerrainStyle.TERRACE_SEAM_SCALE.x, TerrainStyle.TERRACE_SEAM_HEIGHT, size.z * TerrainStyle.TERRACE_SEAM_SCALE.y)

func build_arch(parent: Node3D, base: Vector3) -> void:
	var rock := slab_mesh(TerrainStyle.ARCH_SLAB_SEED)
	for i in TerrainStyle.ARCH_BLOCKS:
		var a := float(i) / float(TerrainStyle.ARCH_BLOCKS - 1) * PI
		var p := base + Vector3(cos(a) * TerrainStyle.ARCH_RADIUS, sin(a) * TerrainStyle.ARCH_HEIGHT + TerrainStyle.ARCH_BASE_HEIGHT, 0)
		var block := mesh_node(parent, "MoonArchBlock%02d" % i, rock, p, TerrainStyle.ARCH_MATERIALS[0] if i % 3 else TerrainStyle.ARCH_MATERIALS[1])
		block.scale = TerrainStyle.ARCH_SCALE
		block.rotation.z = a - PI / 2

func inside_shelf(x: float, z: float, inset := 1.0) -> bool:
	return pow(absf(x) / (TerrainStyle.SHELF_RADIUS.x * inset), TerrainStyle.SHELF_POWER) + pow(absf(z - TerrainStyle.SHELF_CENTER.y) / (TerrainStyle.SHELF_RADIUS.y * inset), TerrainStyle.SHELF_POWER) < 1.0

func expanded_shelf(x: float, z: float) -> bool:
	var angle := atan2(z, x)
	var radius := 1.0 + TerrainStyle.EXPANDED_SHELF_WOBBLE * sin(angle * TerrainStyle.EXPANDED_SHELF_WOBBLE_FREQUENCY + TerrainStyle.EXPANDED_SHELF_WOBBLE_PHASE) + TerrainStyle.EXPANDED_SHELF_WOBBLE_COS * cos(angle * TerrainStyle.EXPANDED_SHELF_WOBBLE_COS_FREQUENCY)
	return pow(absf(x) / (TerrainStyle.EXPANDED_SHELF_RADIUS.x * radius), TerrainStyle.EXPANDED_SHELF_POWER) + pow(absf(z) / (TerrainStyle.EXPANDED_SHELF_DEPTH_RADIUS * radius), TerrainStyle.EXPANDED_SHELF_POWER) < 1.0

func shelf_wall(st: SurfaceTool, a: Vector3, b: Vector3) -> void:
	var levels := TerrainStyle.SHELF_WALL_LEVELS
	var colors := TerrainStyle.SHELF_WALL_COLORS
	for i in 3:
		var p := a.lerp(Vector3(a.x * TerrainStyle.SHELF_WALL_INSET, TerrainStyle.SHELF_WALL_DEPTH, a.z), levels[i])
		var q := b.lerp(Vector3(b.x * TerrainStyle.SHELF_WALL_INSET, TerrainStyle.SHELF_WALL_DEPTH, b.z), levels[i])
		var u := a.lerp(Vector3(a.x * TerrainStyle.SHELF_WALL_INSET, TerrainStyle.SHELF_WALL_DEPTH, a.z), levels[i + 1])
		var v := b.lerp(Vector3(b.x * TerrainStyle.SHELF_WALL_INSET, TerrainStyle.SHELF_WALL_DEPTH, b.z), levels[i + 1])
		var tint: Color = colors[i].lightened(rng.randf_range(0, TerrainStyle.SHELF_WALL_TINT))
		triangle(st, p, u, q, tint)
		triangle(st, q, u, v, tint)

## Collapse thousands of static terrain decorations into one mesh per material.
## The ground and cliff meshes stay separate so their external resources remain
## easy to inspect and replace.
func merge_static_terrain(root: Node3D) -> void:
	var groups := {}
	var to_remove: Array[Node] = []
	_collect_static_meshes(root, Transform3D.IDENTITY, groups, to_remove)
	for node in to_remove:
		node.get_parent().remove_child(node)
		node.free()
	var index := 0
	for key in groups:
		var group: Dictionary = groups[key]
		if group.count == 0:
			continue
		var shape: ArrayMesh = external_mesh(group.tool.commit(), "res://resources/moon/terrain_merged_%02d.res" % index)
		mesh_node(root, "MergedTerrain%02d" % index, shape, Vector3.ZERO, group.material)
		index += 1

func _collect_static_meshes(node: Node, parent_transform: Transform3D, groups: Dictionary, to_remove: Array[Node]) -> void:
	if node is Node3D and not node.visible:
		return
	var transform := parent_transform
	if node is Node3D:
		transform = parent_transform * node.transform
	if node is MeshInstance3D and node.mesh != null and not Metadata.selection_ignored(node) and node.name != "FacetedRegolith" and node.name != "ExposedShelfStrata":
		var material: Material = node.material_override
		var key := material.get_instance_id() if material != null else 0
		if not groups.has(key):
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			tool.set_smooth_group(-1)
			groups[key] = {"tool": tool, "material": material, "count": 0}
		var group: Dictionary = groups[key]
		for surface in node.mesh.get_surface_count():
			group.tool.append_from(node.mesh, surface, transform)
		group.count += 1
		to_remove.append(node)
	for child in node.get_children():
		_collect_static_meshes(child, transform, groups, to_remove)

func build_outer_landscape() -> Node3D:
	var landscape := Node3D.new()
	landscape.name = "OuterHighlands"
	for i in TerrainStyle.OUTER_ESCARPMENTS.size():
		var p: Vector3 = TerrainStyle.OUTER_ESCARPMENTS[i]
		if not clear_of_lanes(p, TerrainStyle.OUTER_ESCARPMENT_CLEARANCE):
			continue
		p.y = height_at(p.x, p.z) + TerrainStyle.OUTER_ESCARPMENT_OFFSET
		terrace(landscape, "OuterEscarpment%02d" % i, p, Vector3(TerrainStyle.OUTER_ESCARPMENT_WIDTH, TerrainStyle.OUTER_ESCARPMENT_BASE_HEIGHT + (i % 3) * TerrainStyle.OUTER_ESCARPMENT_HEIGHT_STEP, TerrainStyle.OUTER_ESCARPMENT_DEPTH), TerrainStyle.ESCARPMENT_LAYERS)
	var rock := slab_mesh(TerrainStyle.OUTER_SLAB_SEED)
	for i in TerrainStyle.OUTER_SCREE_COUNT:
		var p := Vector3(rng.randf_range(TerrainStyle.OUTER_SCREE_RECT.position.x, TerrainStyle.OUTER_SCREE_RECT.end.x), 0, rng.randf_range(TerrainStyle.OUTER_SCREE_RECT.position.y, TerrainStyle.OUTER_SCREE_RECT.end.y))
		if inside_shelf(p.x, p.z) or not expanded_shelf(p.x * TerrainStyle.OUTER_CRYSTAL_SHELF_SCALE, p.z * TerrainStyle.OUTER_CRYSTAL_SHELF_SCALE) or not clear_of_lanes(p, TerrainStyle.OUTER_SCREE_CLEARANCE):
			continue
		p.y = height_at(p.x, p.z) + TerrainStyle.OUTER_SCREE_HEIGHT_OFFSET
		var node := mesh_node(landscape, "OuterScree%03d" % i, rock, p, stone)
		var size := rng.randf_range(TerrainStyle.OUTER_SCREE_MIN, TerrainStyle.OUTER_SCREE_MAX)
		node.scale = Vector3(size * TerrainStyle.OUTER_SCREE_SCALE, size, size)
		node.rotation.y = rng.randf() * TAU
	var shard := rock_mesh(true)
	var shard_mat := TerrainStyle.CRYSTAL_MATERIAL
	for i in TerrainStyle.OUTER_CRYSTAL_COLONIES.size():
		var p: Vector3 = TerrainStyle.OUTER_CRYSTAL_COLONIES[i]
		if not clear_of_lanes(p, TerrainStyle.OUTER_CRYSTAL_CLEARANCE):
			continue
		for j in TerrainStyle.CRYSTAL_COUNT:
			var point := p + Vector3(rng.randf_range(-TerrainStyle.OUTER_CRYSTAL_OFFSET, TerrainStyle.OUTER_CRYSTAL_OFFSET), 0, rng.randf_range(-TerrainStyle.OUTER_CRYSTAL_OFFSET, TerrainStyle.OUTER_CRYSTAL_OFFSET))
			point.y = height_at(point.x, point.z) + TerrainStyle.OUTER_CRYSTAL_HEIGHT_OFFSET
			var node := mesh_node(landscape, "OuterCrystal%d_%d" % [i, j], shard, point, shard_mat)
			node.scale = Vector3(TerrainStyle.OUTER_CRYSTAL_SCALE.x, rng.randf_range(TerrainStyle.OUTER_CRYSTAL_SCALE.y, TerrainStyle.OUTER_CRYSTAL_MAX_Y), TerrainStyle.OUTER_CRYSTAL_SCALE.z)
			node.rotation.y = rng.randf() * TAU
	return landscape
