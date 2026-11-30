extends Node3D
## Geometry, layout and environment are authored in scenes; this script
## validates metadata contracts and wires selection.

const Metadata = preload("res://scripts/metadata.gd")

func _ready() -> void:
	Metadata.validate(self)
	$SelectionUI.prepare_selection()
	$CameraControls.selection_requested.connect(_on_selection_requested)

func _on_selection_requested(screen_position: Vector2) -> void:
	var build_manager := get_node_or_null("BuildManager")
	if build_manager != null and build_manager.has_method("handle_selection"):
		if bool(build_manager.call("handle_selection", screen_position)):
			return
	$SelectionUI.select_at(screen_position)
