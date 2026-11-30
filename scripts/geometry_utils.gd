extends RefCounted
## Shared geometry and collision helpers. Selection, navigation, placement and
## combat must measure the same visible bounds and collect the same RIDs so they
## never drift in how they treat a structure or an actor.

const Metadata = preload("res://scripts/metadata.gd")


static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## World-space bounds of the visible, selectable meshes under a node.
static func node_aabb(node: Node3D) -> AABB:
	var result := AABB()
	var found := false
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		var instance := mesh as MeshInstance3D
		if instance.mesh == null or not instance.visible or Metadata.selection_ignored(instance):
			continue
		var bounds := instance.global_transform * instance.mesh.get_aabb()
		if not found:
			result = bounds
			found = true
		else:
			result = result.merge(bounds)
	if node is MeshInstance3D and not found:
		var instance := node as MeshInstance3D
		if instance.mesh != null:
			result = instance.global_transform * instance.mesh.get_aabb()
	return result


## Collects visible mesh bounds in a local frame, used while a blueprint is
## instantiated outside the scene tree.
static func collect_visible_bounds(node: Node, xform: Transform3D, parts: Array[AABB], visible: bool) -> void:
	var local := xform
	var shown := visible
	if node is Node3D:
		local = xform * (node as Node3D).transform
		shown = shown and (node as Node3D).visible
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and shown and not Metadata.selection_ignored(node):
		parts.append(local * (node as MeshInstance3D).mesh.get_aabb())
	for child in node.get_children():
		collect_visible_bounds(child, local, parts, shown)


## Horizontal distance from a point to the visible footprint of a structure.
## Attack ranges are measured to the wall, not the object's origin.
static func structure_distance(structure: Node3D, world: Vector3) -> float:
	if structure == null or not is_instance_valid(structure):
		return INF
	var box := node_aabb(structure)
	if box.size.x <= 0.0 and box.size.z <= 0.0:
		return flat_distance(structure.global_position, world)
	var point := Vector2(world.x, world.z)
	var low := Vector2(box.position.x, box.position.z)
	var high := Vector2(box.end.x, box.end.z)
	var closest := Vector2(clampf(point.x, low.x, high.x), clampf(point.y, low.y, high.y))
	return point.distance_to(closest)


## Adds every collision RID under one node to a shared, de-duplicated list.
static func collect_collision_rids(root: Node, into: Array[RID], seen: Dictionary) -> void:
	if root is CollisionObject3D:
		var root_rid := (root as CollisionObject3D).get_rid()
		if not seen.has(root_rid):
			seen[root_rid] = true
			into.append(root_rid)
	for child in root.find_children("*", "CollisionObject3D", true, false):
		var child_rid := (child as CollisionObject3D).get_rid()
		if not seen.has(child_rid):
			seen[child_rid] = true
			into.append(child_rid)


static func collision_rids(root: Node) -> Array[RID]:
	var rids: Array[RID] = []
	collect_collision_rids(root, rids, {})
	return rids
