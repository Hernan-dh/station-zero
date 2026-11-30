extends Camera3D
## Orthographic orbit camera. Unhandled clicks are emitted for scene-specific picking.

signal selection_requested(screen_position: Vector2)
signal auto_orbit_changed(enabled: bool)

# Distances are world units; pitch and orbit speeds use radians.
const CLICK_DISTANCE := 5.0 # Pixels before a click becomes an orbit drag.
const MIN_ZOOM := 10.0
const MAX_ZOOM := 232.0
const ZOOM_STEP := 2.0
const YAW_SENSITIVITY := 0.006 # Radians per pixel.
const PITCH_SENSITIVITY := 0.004 # Radians per pixel.
const MIN_PITCH := 0.15
const MAX_PITCH := 1.15
const ORBIT_DISTANCE := 65.0
const AUTO_ORBIT_SPEED := 0.08 # Radians per second.
const PAN_LIMIT := Vector2(72.0, 80.0) # Keeps the camera over the battlefield shelf.

@export var yaw := 0.62
@export var pitch := 0.48
@export var zoom := 18.0
@export var camera_target := Vector3(0, 0.8, 0)

var dragging := false
var pan_button := MOUSE_BUTTON_NONE
var _auto_orbit := false
var click_origin := Vector2.ZERO
var click_pending := false
var _initial_yaw: float
var _initial_pitch: float
var _initial_zoom: float
var _initial_target: Vector3

func _ready() -> void:
	_initial_yaw = yaw
	_initial_pitch = pitch
	_initial_zoom = zoom
	_initial_target = camera_target
	update_camera()

func reset_view() -> void:
	yaw = _initial_yaw
	pitch = _initial_pitch
	zoom = _initial_zoom
	camera_target = _initial_target
	dragging = false
	click_pending = false
	pan_button = MOUSE_BUTTON_NONE
	set_auto_orbit(false)
	update_camera()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.is_action("select"):
			if event.pressed:
				click_pending = false
				if event.shift_pressed:
					pan_button = MOUSE_BUTTON_LEFT
					dragging = false
				elif pan_button == MOUSE_BUTTON_NONE:
					dragging = true
					click_origin = event.position
					click_pending = true
			else:
				if click_pending and event.position.distance_to(click_origin) <= CLICK_DISTANCE:
					selection_requested.emit(event.position)
				click_pending = false
				dragging = false
		if event.is_action_pressed("camera_pan"):
			click_pending = false
			pan_button = MOUSE_BUTTON_RIGHT
			dragging = false
		if event.button_index == pan_button and not event.pressed:
			pan_button = MOUSE_BUTTON_NONE
		if event.is_action_pressed("camera_zoom_in"):
			zoom = maxf(MIN_ZOOM, zoom - ZOOM_STEP)
		if event.is_action_pressed("camera_zoom_out"):
			zoom = minf(MAX_ZOOM, zoom + ZOOM_STEP)
	if event is InputEventMouseMotion:
		if pan_button != MOUSE_BUTTON_NONE:
			# Move in the camera's screen plane so the outpost follows the drag.
			# Projection accounts for orthographic zoom and viewport aspect ratio.
			camera_target += project_position(Vector2.ZERO, ORBIT_DISTANCE) - project_position(event.relative, ORBIT_DISTANCE)
		elif dragging:
			if click_pending and event.position.distance_to(click_origin) <= CLICK_DISTANCE:
				return
			click_pending = false
			yaw -= event.relative.x * YAW_SENSITIVITY
			pitch = clampf(pitch + event.relative.y * PITCH_SENSITIVITY, MIN_PITCH, MAX_PITCH)
	if event is InputEventKey and event.is_action_pressed("camera_reset"):
		reset_view()
	if event is InputEventKey and event.is_action_pressed("camera_auto_orbit"):
		set_auto_orbit(not is_auto_orbit())
	update_camera()

func update_camera() -> void:
	camera_target.x = clampf(camera_target.x, -PAN_LIMIT.x, PAN_LIMIT.x)
	camera_target.z = clampf(camera_target.z, -PAN_LIMIT.y, PAN_LIMIT.y)
	global_position = camera_target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * ORBIT_DISTANCE
	size = zoom
	look_at(camera_target)

func _process(delta: float) -> void:
	if _auto_orbit and pan_button == MOUSE_BUTTON_NONE:
		yaw += delta * AUTO_ORBIT_SPEED
		update_camera()
	# Release reliably even if the cursor crosses a UI control.
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		dragging = false
		click_pending = false
	if pan_button != MOUSE_BUTTON_NONE and not Input.is_mouse_button_pressed(pan_button):
		pan_button = MOUSE_BUTTON_NONE

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		dragging = false
		click_pending = false
		pan_button = MOUSE_BUTTON_NONE

func set_auto_orbit(enabled: bool) -> void:
	_auto_orbit = enabled
	auto_orbit_changed.emit(enabled)

func is_auto_orbit() -> bool:
	return _auto_orbit
