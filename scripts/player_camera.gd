extends Camera2D

@export var camera_smoothing_enabled: bool = true
@export_range(5.0, 10.0, 0.1) var camera_smoothing_speed: float = 6.0
@export var camera_zoom: Vector2 = Vector2(5.0, 5.0)

func _ready() -> void:
	position = Vector2.ZERO
	_neutralize_parent_scale()
	enabled = true
	process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
	position_smoothing_enabled = camera_smoothing_enabled
	position_smoothing_speed = camera_smoothing_speed
	var viewport := get_viewport()
	if not viewport.size_changed.is_connected(_on_viewport_size_changed):
		viewport.size_changed.connect(_on_viewport_size_changed)
	_apply_responsive_zoom()
	make_current()
	# Gameplay cameras follow their Player all the way to map exits.  World
	# bounds are useful for static overview cameras, but clamping this camera
	# pushes the active Player toward the edge of the viewport near a doorway.
	_disable_map_limits()

func _on_viewport_size_changed() -> void:
	_apply_responsive_zoom()

func _apply_responsive_zoom() -> void:
	var viewport_height := get_viewport_rect().size.y
	var base_viewport_height := maxf(1.0, float(ProjectSettings.get_setting("display/window/size/viewport_height", 545)))
	if viewport_height <= 0.0:
		zoom = camera_zoom
		return
	# Expanding the logical viewport on tablets would otherwise reveal empty
	# space above and below the playable world. Keep the baseline vertical world
	# coverage and crop horizontally, preserving pixel proportions.
	var height_scale := maxf(1.0, viewport_height / base_viewport_height)
	zoom = camera_zoom * height_scale

func _neutralize_parent_scale() -> void:
	var parent_node := get_parent() as Node2D
	if parent_node == null:
		return

	if is_zero_approx(parent_node.scale.x) or is_zero_approx(parent_node.scale.y):
		return

	# The current player scenes are scaled at the root, so cancel that on the
	# camera to keep the view at a normal zoom while remaining parented.
	scale = Vector2(1.0 / parent_node.scale.x, 1.0 / parent_node.scale.y)

func _disable_map_limits() -> void:
	limit_left = -10000000
	limit_right = 10000000
	limit_top = -10000000
	limit_bottom = 10000000
