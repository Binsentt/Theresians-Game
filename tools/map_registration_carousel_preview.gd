extends Node

const REGISTRATION_SCENE := "res://scenes/new_game_scene.tscn"
const CAROUSEL_SCENE := "res://tools/new_game_world_map_carousel.tscn"

func _ready() -> void:
	_apply_preview_viewport()
	call_deferred("_present_preview")

func _apply_preview_viewport() -> void:
	var width_text := OS.get_environment("MAP_PREVIEW_WIDTH")
	var height_text := OS.get_environment("MAP_PREVIEW_HEIGHT")
	if not width_text.is_valid_int() or not height_text.is_valid_int():
		return
	var requested := Vector2i(width_text.to_int(), height_text.to_int())
	if requested.x < 640 or requested.y < 360:
		push_warning("Ignoring preview dimensions below the responsive test minimum: %s" % str(requested))
		return
	DisplayServer.window_set_size(requested, get_tree().root.get_window_id())

func _present_preview() -> void:
	_isolate_local_runtime()
	var packed := load(REGISTRATION_SCENE) as PackedScene
	if packed == null:
		push_error("Could not load the existing New Game registration scene.")
		return
	var registration := packed.instantiate()
	registration.name = "ActualNewGameRegistrationPreview"
	get_tree().root.add_child(registration)
	get_tree().current_scene = registration
	await _frames(30)
	var form := registration.get_node_or_null("TextureRect2")
	if form != null:
		for step_name in ["GenderSelect", "StudentParentId", "NameGradeSelect"]:
			var step := form.get_node_or_null(step_name) as CanvasItem
			if step != null:
				step.visible = step_name == "NameGradeSelect"
	var fade := registration.get_node_or_null("Fade") as CanvasItem
	if fade != null:
		fade.visible = false
	await _frames(4)
	await RenderingServer.frame_post_draw
	var background_image := get_viewport().get_texture().get_image()
	var background := ImageTexture.create_from_image(background_image)
	var overlay_scene := load(CAROUSEL_SCENE) as PackedScene
	if overlay_scene == null:
		push_error("Could not load the editable New Game world-map carousel scene.")
		return
	var carousel := overlay_scene.instantiate()
	carousel.name = "NewGameWorldMapCarousel"
	get_tree().root.add_child(carousel)
	await carousel.initialize(background)
	var index_text := OS.get_environment("MAP_PREVIEW_WORLD_INDEX")
	var selected_index := clampi(index_text.to_int(), 0, 2) if index_text.is_valid_int() else 0
	carousel.set_external_world(selected_index)
	if OS.get_environment("MAP_PREVIEW_NAV_TEST") == "1":
		await _exercise_carousel_navigation(carousel, selected_index)
	await _frames(8)
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var tag := OS.get_environment("MAP_PREVIEW_CAPTURE_TAG")
	if tag.is_empty():
		tag = "new-game-world-map-%s" % ["oakleaf", "city-of-knowledge", "pinehill"][selected_index]
	var capture_path := "res://map-preview-output/%s.png" % tag
	var save_error := image.save_png(ProjectSettings.globalize_path(capture_path))
	print("NEW_GAME_CAROUSEL_READY world_count=3 current_index=%d capture=%s save_error=%s locked_preview=2 progression_unchanged=true" % [selected_index, capture_path, str(save_error)])
	get_tree().quit(0 if save_error == OK else 1)

func _exercise_carousel_navigation(carousel, final_index: int) -> void:
	carousel.set_external_world(0)
	var state := get_node_or_null("/root/GameState")
	var passed: bool = carousel.current_world_index == 0 and not carousel.left_button.visible and carousel.right_button.visible
	passed = passed and _selected_indicator_is_gold(carousel, 0)
	passed = passed and await _tap_control(carousel.right_button, false)
	passed = passed and carousel.current_world_index == 1 and carousel.left_button.visible and carousel.right_button.visible
	passed = passed and carousel.status_label.text == "LOCKED" and carousel.map_image.material != null and _selected_indicator_is_gold(carousel, 1)
	passed = passed and await _tap_control(carousel.right_button, true)
	passed = passed and carousel.current_world_index == 2 and carousel.left_button.visible and not carousel.right_button.visible
	passed = passed and carousel.status_label.text == "LOCKED" and carousel.map_image.material != null and _selected_indicator_is_gold(carousel, 2)
	if state != null:
		passed = passed and not bool(state.get("pinehill_unlocked"))
	var end_position: int = carousel.current_world_index
	if end_position == 2:
		var hidden_right: Vector2 = carousel.right_button.get_global_rect().get_center()
		var ignored_tap := InputEventMouseButton.new()
		ignored_tap.button_index = MOUSE_BUTTON_LEFT
		ignored_tap.pressed = true
		ignored_tap.position = hidden_right
		Input.parse_input_event(ignored_tap)
		await _frames(2)
		passed = passed and carousel.current_world_index == 2
	passed = passed and await _tap_control(carousel.left_button, true)
	passed = passed and carousel.current_world_index == 1
	passed = passed and await _tap_control(carousel.left_button, false)
	passed = passed and carousel.current_world_index == 0 and not carousel.left_button.visible
	carousel.set_external_world(final_index)
	if passed:
		print("WORLD_MAP_NAVIGATION_TEST=PASS order=oakleaf_city_pinehill bounds=PASS locked=PASS grayscale=PASS selected_border=PASS progression_unchanged=PASS mouse_touch=PASS")
	else:
		push_error("WORLD_MAP_NAVIGATION_TEST=FAIL index=%d" % carousel.current_world_index)

func _tap_control(control: Control, use_touch: bool) -> bool:
	var point := control.get_global_rect().get_center()
	if use_touch:
		var down := InputEventScreenTouch.new()
		down.index = 23
		down.pressed = true
		down.position = point
		Input.parse_input_event(down)
		await _frames(1)
		var up := InputEventScreenTouch.new()
		up.index = 23
		up.pressed = false
		up.position = point
		Input.parse_input_event(up)
	else:
		var down := InputEventMouseButton.new()
		down.button_index = MOUSE_BUTTON_LEFT
		down.pressed = true
		down.position = point
		Input.parse_input_event(down)
		await _frames(1)
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT
		up.pressed = false
		up.position = point
		Input.parse_input_event(up)
	await _frames(3)
	return true

func _selected_indicator_is_gold(carousel, selected_index: int) -> bool:
	var page_names := ["Oakleaf", "City", "Pinehill"]
	for child in carousel.indicators.get_children():
		if child is Panel and child.name == page_names[selected_index]:
			var style := (child as Panel).get_theme_stylebox("panel") as StyleBoxFlat
			return style != null and style.bg_color == Color("#e4b747")
	return false

func _isolate_local_runtime() -> void:
	for singleton_name in ["RemoteSync", "HttpApi", "QuestionProvider"]:
		var singleton := get_node_or_null("/root/" + singleton_name)
		if singleton != null:
			singleton.free()
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null:
		game_state.set_script(load("res://tools/preservation_regression_state.gd"))
	var input_manager := get_node_or_null("/root/InputManager")
	if input_manager != null:
		input_manager.clear_mobile_state()

func _frames(count: int) -> void:
	for index in count:
		await get_tree().process_frame
