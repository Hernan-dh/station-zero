extends RefCounted
## Canonical outpost and battlefield layout shared by the content generators.
## Equipment placements come from the saved main scene, so there is one
## editable source for outpost object transforms.

const Metadata = preload("res://scripts/metadata.gd")
const OUTPOST_SCENE := "res://scenes/outpost.tscn"
const HABITAT_GROUP := &"habitat"
const ENEMY_MODEL_GROUP := &"enemy_models"

const CORE := Vector3(0, 0, -.65)
const ENTRANCES := {"Left": -PI / 2, "Right": PI / 2, "Rear": PI}
const GATE_OUTER := {"Left": 7.85, "Right": 7.85, "Rear": 6.45}

## The playable battlefield is a broad open shelf, not a set of authored roads.
## Lanes are perimeter spawn positions; runtime navigation finds the path from
## there to the habitat and around whatever the player builds.
const BATTLEFIELD_RADIUS := 74.0
const BATTLEFIELD_CAMERA_LIMIT := 72.0
const SPAWN_RADIUS := 66.0
const ATTACK_LANE_COUNT := 16
const ATTACK_LANE_ANGLE_OFFSET := 0.19
const ATTACK_LANE_MID_RADIUS := 42.0
const ATTACK_LANE_INNER_RADIUS := 24.0
const ATTACK_LANE_ARRIVAL_RADIUS := 7.2
const ATTACK_LANE_WANDER := 0.09

## Broad, graded open areas where the player can freely place construction.
const CONSTRUCTION_CLEARINGS := [
	Vector3(-38, 0, -22),
	Vector3(40, 0, 2),
	Vector3(-10, 0, 44),
	Vector3(16, 0, -46),
	Vector3(-46, 0, 26),
	Vector3(34, 0, -34),
]

## Reads the placed equipment and structures from the main scene. Equipment is
## discovered from the selection metadata rather than a duplicated node-name
## list, so adding or renaming a building does not require editing this module.
static func outpost_layout() -> Dictionary:
	var result := {
		"valid": false,
		"equipment": {},
		"structures": [],
	}
	var packed := load(OUTPOST_SCENE) as PackedScene
	if packed == null:
		push_error("Could not load %s." % OUTPOST_SCENE)
		return result
	var root := packed.instantiate()
	for child in root.get_children():
		if not child is Node3D or child.is_in_group(ENEMY_MODEL_GROUP):
			continue
		var structure_name := Metadata.display_name(child)
		if structure_name.is_empty():
			continue
		var position := Vector3((child as Node3D).position.x, 0, (child as Node3D).position.z)
		result.structures.append({"position": position, "display_name": structure_name})
		if not child.is_in_group(HABITAT_GROUP):
			result.equipment[child.name] = {"position": position, "display_name": structure_name}
	result.valid = not result.equipment.is_empty()
	if not result.valid:
		push_error("No selectable equipment found in %s." % OUTPOST_SCENE)
	root.free()
	return result

static func lane_angle(index: int) -> float:
	return float(index) * TAU / float(ATTACK_LANE_COUNT) + ATTACK_LANE_ANGLE_OFFSET
