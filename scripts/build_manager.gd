extends Node3D
## Runtime construction coordinator. Blueprint data lives in build_catalog.gd,
## placement validation and collision in build_placement.gd, and the translucent
## preview in build_preview.gd. This script owns mode state, input, demolition,
## economy integration and the UI-facing signals.

signal structure_built(structure: Node3D)
signal structure_demolished(structure: Node3D)
signal blueprint_changed(blueprint_id: String)
signal demolition_changed(active: bool)
signal placement_feedback(message: String, valid: bool)
signal notice(message: String, is_error: bool)

const Catalog = preload("res://scripts/build_catalog.gd")
const Placement = preload("res://scripts/build_placement.gd")
const Preview = preload("res://scripts/build_preview.gd")
const Metadata = preload("res://scripts/metadata.gd")

const ROTATION_STEP := PI / 12.0
const DEMOLITION_REFUND := 0.5
const PREVIEW_INTERVAL := 0.1

@export var camera: Camera3D
@export var selection_ui: Node
@export var economy: Node
@export var structures_root: Node3D

var _blueprints: Array = []
var _by_id: Dictionary = {}
var _bounds: Dictionary = {}
var _footprints: Dictionary = {}
var _counts: Dictionary = {}
var _built: Dictionary = {}
var _active_id := ""
var _demolishing := false
var _last_hit := Vector3.ZERO
var _last_valid := false
var _yaw := 0.0
var _manual_rotation := false
var _last_feedback := ""
var _last_feedback_valid := false
var _preview_timer := 0.0
var _last_pointer := Vector2.INF
var _preview_dirty := true
var _placement: Placement
var _preview: Preview

func _ready() -> void:
	add_to_group("construction_manager")
	if structures_root == null:
		structures_root = get_parent() as Node3D
	if camera == null and get_parent() != null:
		camera = get_parent().get_node_or_null("CameraControls") as Camera3D
	if economy == null and get_parent() != null:
		economy = get_parent().get_node_or_null("Economy")
	_blueprints = Catalog.definitions()
	for blueprint in _blueprints:
		var id: String = blueprint.id
		_by_id[id] = blueprint
		_bounds[id] = Placement.bounds(blueprint.scene)
		_footprints[id] = Placement.footprint(_bounds[id])
		_counts[id] = 0
	_placement = Placement.new(self)
	_preview = Preview.new()
	_preview.name = "BuildPreview"
	add_child(_preview)

func get_blueprints() -> Array:
	return _blueprints

func get_blueprint(blueprint_id: String) -> Dictionary:
	return _by_id.get(blueprint_id, {})

func active_blueprint_id() -> String:
	return _active_id

func is_placing() -> bool:
	return not _active_id.is_empty()

func is_demolishing() -> bool:
	return _demolishing

func placement_yaw() -> float:
	return _yaw

func select_blueprint(blueprint_id: String) -> void:
	if not _by_id.has(blueprint_id):
		return
	if _active_id == blueprint_id:
		cancel_placement()
		return
	if _demolishing:
		_set_demolishing(false)
	var blueprint: Dictionary = _by_id[blueprint_id]
	if economy != null and not bool(economy.call("can_afford", blueprint.cost)):
		notice.emit("INSUFFICIENT MATERIALS • NEED %d" % blueprint.cost, true)
		return
	_active_id = blueprint_id
	_manual_rotation = false
	_yaw = 0.0
	_preview.apply_blueprint(blueprint.scene, _footprints[blueprint_id])
	_preview.rotation.y = _yaw
	_preview.visible = true
	_last_feedback = ""
	_last_feedback_valid = false
	_preview_dirty = true
	_preview_timer = 0.0
	blueprint_changed.emit(_active_id)

func cancel_placement() -> void:
	if _active_id.is_empty():
		return
	_active_id = ""
	_preview.visible = false
	_manual_rotation = false
	_last_feedback = ""
	_last_feedback_valid = false
	blueprint_changed.emit("")

func start_demolition() -> void:
	if _demolishing:
		return
	if not _active_id.is_empty():
		cancel_placement()
	_set_demolishing(true)
	notice.emit("DEMOLITION MODE • CLICK A CONSTRUCTED STRUCTURE", false)

func cancel_demolition() -> void:
	if not _demolishing:
		return
	_set_demolishing(false)

func toggle_demolition() -> void:
	if _demolishing:
		cancel_demolition()
	else:
		start_demolition()

func rotate_placement(steps: int) -> void:
	if _active_id.is_empty() or steps == 0:
		return
	_manual_rotation = true
	_yaw = wrapf(_yaw + float(steps) * ROTATION_STEP, -PI, PI)
	if is_instance_valid(_preview):
		_preview.rotation.y = _yaw
		_preview_dirty = true
		_preview_timer = 0.0
		_emit_feedback("READY • ROTATION %03d°" % roundi(fposmod(rad_to_deg(_yaw), 360.0)), true)

func rotate_left() -> void:
	rotate_placement(-1)

func rotate_right() -> void:
	rotate_placement(1)

## Called from the outpost click router. Returns true while placement or
## demolition mode consumes the click, even when the chosen spot is invalid.
func handle_selection(screen_position: Vector2) -> bool:
	if _demolishing:
		_handle_demolition_click(screen_position)
		return true
	if _active_id.is_empty():
		return false
	var hit := _placement.raycast_terrain(camera, screen_position)
	if hit.is_empty():
		notice.emit("AIM AT OPEN TERRAIN TO PLACE", true)
		return true
	_try_build(_active_id, hit.position)
	return true

## Validates an oriented footprint against terrain and surrounding obstacles.
## Returns a dictionary with valid, reason, ground and yaw.
func evaluate_placement(blueprint_id: String, world_position: Vector3, yaw := INF) -> Dictionary:
	return _evaluate(blueprint_id, world_position, yaw, false)

func _evaluate_preview(blueprint_id: String, world_position: Vector3, yaw: float) -> Dictionary:
	return _evaluate(blueprint_id, world_position, yaw, true)

func _evaluate(blueprint_id: String, world_position: Vector3, yaw: Variant, use_cache: bool) -> Dictionary:
	if not _by_id.has(blueprint_id):
		return {"valid": false, "reason": "UNKNOWN BLUEPRINT", "ground": world_position.y, "yaw": 0.0}
	var placement_yaw := _placement_yaw(world_position) if is_inf(yaw) else float(yaw)
	return _placement.evaluate(_footprints[blueprint_id], world_position, placement_yaw, use_cache)

func can_place_at(blueprint_id: String, world_position: Vector3, yaw := INF) -> bool:
	return bool(evaluate_placement(blueprint_id, world_position, yaw).valid)

## Builds a structure at a world position. Returns the instance, or null when
## the spot is invalid or the outpost cannot pay.
func build_at(blueprint_id: String, world_position: Vector3, yaw := INF) -> Node3D:
	if not _by_id.has(blueprint_id):
		return null
	var placement := evaluate_placement(blueprint_id, world_position, yaw)
	if not bool(placement.valid):
		notice.emit(str(placement.reason), true)
		return null
	var blueprint: Dictionary = _by_id[blueprint_id]
	if economy != null and not bool(economy.call("spend", blueprint.cost)):
		notice.emit("INSUFFICIENT MATERIALS • NEED %d" % blueprint.cost, true)
		return null

	var structure := (blueprint.scene as PackedScene).instantiate() as Node3D
	_counts[blueprint_id] += 1
	var index: int = _counts[blueprint_id]
	structure.name = "%s%02d" % [blueprint.node_name, index]
	Metadata.set_display_name(structure, "%s %02d" % [blueprint.name, index])
	structure.add_to_group("structures")
	if blueprint.defense:
		structure.add_to_group("defenses")
	structure.set("energy_use", blueprint.energy_use)
	structure.set("energy_generation", blueprint.energy_generation)
	if blueprint.has("stored_capacity"):
		structure.set("stored_capacity", blueprint.stored_capacity)
	Placement.add_collider(structure, _bounds[blueprint_id], _footprints[blueprint_id])
	var ground := float(placement.ground)
	var base_offset := float(_footprints[blueprint_id].base_offset)
	structure.position = structures_root.to_local(Vector3(world_position.x, ground + base_offset, world_position.z))
	structure.rotation.y = float(placement.yaw)
	structures_root.add_child(structure)
	_built[structure.get_instance_id()] = {"id": blueprint_id, "name": blueprint.name, "cost": blueprint.cost}
	if structure.has_signal("destroyed"):
		structure.connect("destroyed", _on_built_structure_destroyed.bind(structure), CONNECT_ONE_SHOT)
	var navigation := get_tree().get_first_node_in_group("battlefield_navigation")
	if navigation != null and navigation.has_method("notify_environment_changed"):
		navigation.notify_environment_changed()
	structure_built.emit(structure)
	notice.emit("%s CONSTRUCTED • %d MATERIALS LEFT" % [blueprint.name.to_upper(), int(economy.call("get_materials")) if economy != null else 0], false)
	if economy != null and not bool(economy.call("can_afford", blueprint.cost)):
		cancel_placement()
	blueprint_changed.emit(_active_id)
	return structure

## Removes a constructed structure and refunds part of its material cost.
func demolish_structure(structure: Node3D) -> bool:
	if not is_instance_valid(structure) or structure.is_queued_for_deletion():
		return false
	if not _built.has(structure.get_instance_id()):
		return false
	var info: Dictionary = _built[structure.get_instance_id()]
	_built.erase(structure.get_instance_id())
	var refund := int(round(float(info.cost) * DEMOLITION_REFUND))
	if economy != null and refund > 0:
		economy.call("add_materials", float(refund))
	structure_demolished.emit(structure)
	var navigation := get_tree().get_first_node_in_group("battlefield_navigation")
	var parent := structure.get_parent()
	if parent != null:
		parent.remove_child(structure)
	if navigation != null and navigation.has_method("notify_environment_changed"):
		navigation.notify_environment_changed()
	structure.queue_free()
	notice.emit("%s DEMOLISHED • +%d MATERIALS" % [str(info.name).to_upper(), refund], false)
	return true

func _try_build(blueprint_id: String, world_position: Vector3) -> void:
	build_at(blueprint_id, world_position, _placement_yaw(world_position))

func _handle_demolition_click(screen_position: Vector2) -> void:
	var hit := _placement.raycast(camera, screen_position, 0xFFFFFFFF)
	if hit.is_empty():
		notice.emit("CLICK A CONSTRUCTED STRUCTURE TO DEMOLISH", true)
		return
	var target := _demolition_target(hit.collider as Node)
	if target == null:
		notice.emit("ONLY CONSTRUCTED STRUCTURES CAN BE DEMOLISHED", true)
		return
	demolish_structure(target)

func _demolition_target(collider: Node) -> Node3D:
	var pending := collider
	while pending != null and pending != structures_root:
		if pending is Node3D and _built.has(pending.get_instance_id()):
			return pending as Node3D
		pending = pending.get_parent()
	return null

func _on_built_structure_destroyed(structure: Node3D) -> void:
	if is_instance_valid(structure):
		_built.erase(structure.get_instance_id())

func _set_demolishing(active: bool) -> void:
	_demolishing = active
	demolition_changed.emit(_demolishing)

func _process(delta: float) -> void:
	if _active_id.is_empty() or camera == null:
		return
	_preview_timer -= delta
	var screen_position := get_viewport().get_mouse_position()
	if screen_position == _last_pointer and not _preview_dirty and _preview_timer > 0.0:
		return
	_last_pointer = screen_position
	_preview_dirty = false
	_preview_timer = PREVIEW_INTERVAL
	var hit := _placement.raycast_terrain(camera, screen_position)
	_preview.visible = not hit.is_empty()
	if hit.is_empty():
		_last_valid = false
		_emit_feedback("AIM AT OPEN TERRAIN TO PLACE", false)
		return
	_last_hit = hit.position
	var yaw := _placement_yaw(_last_hit)
	if not _manual_rotation:
		_yaw = yaw
	var placement := _evaluate_preview(_active_id, _last_hit, yaw)
	_last_valid = bool(placement.valid)
	var ground := float(placement.ground)
	var base_offset := float(_footprints[_active_id].base_offset)
	_preview.place_at(_last_hit, ground, base_offset, yaw, _last_valid)
	if _last_valid:
		_emit_feedback("READY • ROTATION %03d°" % roundi(fposmod(rad_to_deg(yaw), 360.0)), true)
	else:
		_emit_feedback(str(placement.reason), false)

func _emit_feedback(message: String, valid: bool) -> void:
	if message == _last_feedback and valid == _last_feedback_valid:
		return
	_last_feedback = message
	_last_feedback_valid = valid
	placement_feedback.emit(message, valid)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("build_demolish"):
		toggle_demolition()
		get_viewport().set_input_as_handled()
		return
	if _active_id.is_empty():
		if _demolishing and (event.is_action_pressed("ui_cancel") or _is_cancel_click(event)):
			cancel_demolition()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("build_rotate_left"):
		rotate_left()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("build_rotate_right"):
		rotate_right()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") or _is_cancel_click(event):
		cancel_placement()
		get_viewport().set_input_as_handled()

func _is_cancel_click(event: InputEvent) -> bool:
	if not event is InputEventMouseButton:
		return false
	var mouse := event as InputEventMouseButton
	return mouse.pressed and mouse.button_index == MOUSE_BUTTON_RIGHT

func _placement_yaw(world_position: Vector3) -> float:
	return _yaw if _manual_rotation else _yaw_for(world_position)

func _yaw_for(world_position: Vector3) -> float:
	# Face the structure away from the outpost centre. Walls end up tangent to
	# the perimeter because their long axis is local X.
	return atan2(world_position.x, world_position.z)
