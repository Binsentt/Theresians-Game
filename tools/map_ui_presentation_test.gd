extends "res://tools/gameplay_battle_tree_audit.gd"

var observed: Array[Dictionary] = []
var skipped_viewports: Array[Dictionary] = []
const VIEWPORTS := [Vector2i(1134, 509), Vector2i(1215, 545), Vector2i(1280, 720), Vector2i(1920, 1080)]
var _ui_run_id := ""

func _run() -> void:
	# UI presentation checks do not depend on the ambient music scene watcher.
	await _release_test_music()
	_ui_run_id = "%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	for autoload_name in ["QuestionProvider"]:
		get_node("/root/" + autoload_name).free()
	var remote_sync := get_node("/root/RemoteSync")
	remote_sync.set_script(ResultCapture)
	results = remote_sync as ResultCapture
	var http_api := get_node("/root/HttpApi")
	http_api.set_script(PoolTransport)
	transport = http_api as PoolTransport
	state = get_node("/root/GameState")
	state.set_script(load("res://tools/preservation_regression_state.gd"))
	inputs = get_node("/root/InputManager")
	interactions = get_node("/root/InteractionManager")
	get_tree().current_scene = null
	for role in ["Tutorial", "Civilian", "Teacher", "Bandit"]:
		await _world_dialogue(role)
	await _timeout_presentation()
	_expect(await _wait_for_notifications_idle(8.0), "Quest notification timers complete before UI test shutdown")
	var failed := checks.filter(func(c: Dictionary) -> bool: return not c.passed).size()
	var output_path := "user://qa_test_artifacts/map-ui-presentation-%s.json" % _ui_run_id
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_path).get_base_dir())
	var out := FileAccess.open(output_path, FileAccess.WRITE)
	if out == null:
		push_error("Could not create the map UI presentation result file.")
		get_tree().quit(1)
		return
	out.store_string(JSON.stringify({"passed": checks.size() - failed, "failed": failed,
		"checks": checks, "observed": observed, "skipped_viewports": skipped_viewports,
		"pointer_events": pointer_events, "live_requests": 0}, "\t"))
	out.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(state.fixture_path))
	print("MAP_UI_PRESENTATION_TEST " + JSON.stringify({"passed": checks.size() - failed, "failed": failed}))
	await _release_test_music()
	get_tree().quit(1 if failed else 0)


func _release_test_music() -> void:
	var music_manager := get_node_or_null("/root/MusicManager")
	if music_manager == null:
		return
	music_manager.set_process(false)
	if music_manager.has_method("stop_music"):
		await music_manager.stop_music()
	var player := music_manager.get_node_or_null("BackgroundMusicPlayer") as AudioStreamPlayer
	if player != null and player.playing:
		player.stop()
	if player != null:
		player.stream = null
	await get_tree().process_frame
	await get_tree().process_frame
	# Allow the audio server to release its playback reference after stop().
	await get_tree().create_timer(0.25).timeout

func _resize_window(dimensions: Vector2i) -> bool:
	get_window().size = dimensions
	if _is_headless_runtime():
		# Headless Godot has no rendered-frame signal. Process frames so Control
		# anchors and container geometry can settle without waiting for a draw.
		await get_tree().process_frame
		await get_tree().process_frame
	else:
		await get_tree().create_timer(0.25).timeout
		if not await _wait_for_rendered_frame():
			var no_frame := {"requested": str(dimensions), "actual": str(get_window().size), "reason": "Graphical renderer did not complete a frame after resize."}
			skipped_viewports.append(no_frame)
			print("SKIP_VIEWPORT " + JSON.stringify(no_frame))
			return false
	if get_window().size != dimensions:
		var skipped := {"requested": str(dimensions), "actual": str(get_window().size), "reason": "Godot window refused resize; no responsive-layout claim is made for this size."}
		skipped_viewports.append(skipped)
		print("SKIP_VIEWPORT " + JSON.stringify(skipped))
		return false
	return true


func _is_headless_runtime() -> bool:
	return DisplayServer.get_name() == "headless"


func _wait_for_rendered_frame(timeout_ms: int = 1000) -> bool:
	var rendered := [false]
	var callback := func() -> void:
		rendered[0] = true
	RenderingServer.frame_post_draw.connect(callback, CONNECT_ONE_SHOT)
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not rendered[0] and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not rendered[0] and RenderingServer.frame_post_draw.is_connected(callback):
		RenderingServer.frame_post_draw.disconnect(callback)
	return bool(rendered[0])

func _world_dialogue(role: String) -> void:
	state.start_new_game(PROFILE, false)
	if role != "Tutorial":
		state.complete_tutorial_activity()
		state.current_task_index = 2 if role == "Bandit" else 1
	var scene := await _load(HOUSE if role == "Tutorial" else (TEACHER if role == "Teacher" else OAK))
	var player := get_tree().get_first_node_in_group("player_character") as Node2D
	player.set_physics_process(false)
	if role == "Tutorial":
		scene.get_node("NPCTeacher").set_physics_process(false)
		scene.get_node("NPCTeacher").start_tutorial()
	else:
		player.global_position = Vector2(-2000, -2000)
		for frame in 4:
			await get_tree().physics_frame
		var sensor: Node2D
		if role == "Civilian":
			scene.get_node("NPC").set_physics_process(false)
			sensor = scene.get_node("NPC/Visual/Area2D/CollisionShape2D")
		elif role == "Teacher":
			sensor = scene.get_node("Teacher/Area2D2/CollisionShape2D")
		else:
			sensor = scene.get_node("Bandits/BanditTaskTrigger/CollisionShape2D")
		player.global_position = sensor.global_position
		for frame in 5:
			await get_tree().physics_frame
		await _tap(scene)
	var panel := scene.get_node("CanvasLayer/Panel" if role == "Tutorial" else "CanvasLayer/DialoguePanel") as Control
	_expect(panel.is_visible_in_tree() and not state.battle_active, role + " actual interaction opens world dialogue only")
	for dimensions in VIEWPORTS:
		if not await _resize_window(dimensions):
			continue
		var rect := panel.get_global_rect()
		var viewport := panel.get_viewport_rect().size
		var act := _button(scene).get_global_rect()
		var label := role + " at " + str(dimensions)
		if role == "Tutorial":
			_expect(absf(rect.position.x - 4.0) < 1.5 and absf(rect.end.x - viewport.x) < 1.5, label + " preserves the full-width Tutorial panel's authored side insets")
			_expect(rect.position.y >= viewport.y * 0.75 and absf(viewport.y - rect.end.y) < 1.5, label + " preserves the bottom-anchored Tutorial instruction panel")
		else:
			_expect(absf(rect.position.x - viewport.x * 0.055) < 1.5 and absf(rect.end.x - viewport.x * 0.725) < 1.5,
				label + " matches the approved left edge while reserving space for the ACT control")
			_expect(rect.end.x <= act.position.x - viewport.x * 0.04,
				label + " leaves at least four percent of viewport width between dialogue and the actual ACT control")
			_expect(absf(rect.position.y - viewport.y * 0.675) < 1.5 and absf(rect.end.y - viewport.y * 0.875) < 1.5,
				label + " matches the approved fixed lower-panel vertical placement")
		if role == "Tutorial":
			_expect(absf(rect.size.y - (viewport.y * 0.215 - 0.1749878)) < 1.5, label + " original Tutorial panel height preserved")
		else:
			_expect(absf(rect.size.y - viewport.y * 0.20) < 1.5, label + " keeps a fixed 20-percent viewport height")
		var old_position := player.global_position
		player.global_position += Vector2(24, 0)
		await _frames(2)
		_expect(panel.get_global_rect() == rect, label + " independent of player/world position")
		player.global_position = old_position
		var data := {"role": role, "requested_window": str(dimensions), "actual_window": str(get_window().size),
			"viewport": str(viewport), "dialogue": str(rect), "act": str(act)}
		if role == "Tutorial":
			var next := panel.get_node("Button") as Control
			var shift := Vector2(0, viewport.y - 40.0 - rect.end.y)
			var projected_next := Rect2(next.get_global_rect().position + shift, next.size)
			data.projected_bottom_next = str(projected_next)
			data.projected_next_act_overlap = str(projected_next.intersection(act))
			_expect(not next.get_global_rect().intersects(act), label + " preserved Tutorial Next remains clear of ACT")
			# In-memory preview only, never saved to product source.
			var original_position := panel.position
			panel.position += shift
			await _capture_ui("tutorial-bottom-preview-" + str(dimensions.x))
			panel.position = original_position
		else:
			_expect(not rect.intersects(act), label + " dialogue clear of ACT")
			_expect(not _button(scene, "up").is_visible_in_tree() and _button(scene).is_visible_in_tree(), label + " approved dialogue control lifecycle")
		await _capture_ui(role.to_lower() + "-" + str(dimensions.x))
		observed.append(data)
	# Closing a civilian greeting exercises the same one-line/final-close host.
	if role == "Civilian":
		await _tap(scene)
		_expect(not panel.visible and not state.battle_active, "Civilian final deliberate close remains one interaction")
	elif role == "Teacher" or role == "Bandit":
		# Exercise the real scene-exit cancellation path while each interaction is
		# awaiting dialogue. This must clear dialogue state without completing a
		# quest or starting a battle as a side effect of leaving the world.
		var task_index_before_exit: int = int(state.current_task_index)
		var previous_world: Node = scene
		var change_result: int = get_tree().change_scene_to_file(OAK)
		_expect(change_result == OK, role + " interrupted dialogue test can leave the world")
		if change_result == OK:
			await get_tree().scene_changed
			await _frames(3)
			_expect(not is_instance_valid(previous_world), role + " interrupted dialogue releases the previous world")
			_expect(state.get_mode() == state.GameMode.EXPLORATION and not state.battle_active,
				role + " interrupted dialogue restores exploration without starting a battle")
			_expect(state.current_task_index == task_index_before_exit,
				role + " interrupted dialogue does not advance the quest")

func _timeout_presentation() -> void:
	state.start_new_game(PROFILE, false)
	state.complete_tutorial_activity()
	var scene := await _load(OAK)
	var hud := scene.get_node("GameHUD")
	var panel := hud.get_node("GameOverOverlay/PanelContainer") as Control
	var overlay := hud.get_node("GameOverOverlay") as Control
	var backdrop := hud.get_node("GameOverOverlay/ColorRect") as ColorRect
	var heading := panel.get_node("VBoxContainer/Label") as Label
	var description := panel.get_node("VBoxContainer/Description") as Label
	var spacer := panel.get_node("VBoxContainer/ContentSpacer") as Control
	var buttons_row := panel.get_node("VBoxContainer/ButtonsRow") as HBoxContainer
	var yes_button := buttons_row.get_node("YesButton") as Button
	var button := buttons_row.get_node("NoButton") as Button
	var old_style := panel.get_theme_stylebox("panel")
	var old_minutes: int = state.playtime_limit_minutes
	_expect(heading.text == "GAME OVER" and heading.get_theme_font_size("font_size") == 20, "Normal game-over presentation remains original before timeout")
	# RemoteSync calls this HUD entry point only after the daily save/session-close
	# workflow. GameHUD is not directly connected to GameState.time_limit_reached.
	hud.call("show_time_limit_reached")
	get_tree().paused = true
	for dimensions in VIEWPORTS:
		if not await _resize_window(dimensions):
			continue
		var viewport := panel.get_viewport_rect().size
		var rect := panel.get_global_rect()
		var heading_rect := heading.get_global_rect()
		var description_rect := description.get_global_rect()
		_expect(rect.size.x <= 340.0 and rect.size.y <= 170.0, "Timeout preserves the compact 340x170 panel at " + str(dimensions))
		_expect(rect.get_center().is_equal_approx(viewport * 0.5), "Timeout preserves center at " + str(dimensions))
		_expect(heading.get_theme_font_size("font_size") == 12 and description.get_theme_font_size("font_size") == 11 and button.get_theme_font_size("font_size") == 11, "Timeout text fits the compact panel at modest readable font sizes at " + str(dimensions))
		_expect(heading.text == "DAILY PLAYTIME COMPLETE" and description.text == "You have reached today's playtime limit.\nYour progress has been saved." and button.text == "RETURN TO MAIN MENU", "Daily-limit modal uses the approved saved-progress wording")
		_expect(not yes_button.visible and buttons_row.alignment == BoxContainer.ALIGNMENT_CENTER, "Daily-limit modal cannot retry and centers its single safe action")
		var button_rect := button.get_global_rect()
		_expect(button.is_visible_in_tree() and not button.disabled and rect.encloses(button_rect), "Timeout Return button is visible, enabled, and contained by its panel at " + str(dimensions))
		_expect(overlay.z_index >= 100 and overlay.mouse_filter == Control.MOUSE_FILTER_STOP, "Game-over modal draws above and blocks background HUD interaction at " + str(dimensions))
		_expect(backdrop.get_global_rect().size.is_equal_approx(viewport), "Game-over dimmer covers the complete viewport without extending past its edges at " + str(dimensions))
		_expect(rect.encloses(heading_rect) and rect.encloses(description_rect) and rect.encloses(button_rect), "Title, description, and button all remain inside the modal at " + str(dimensions))
		_expect(is_equal_approx(heading_rect.get_center().x, rect.get_center().x) and description.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and button.alignment == HORIZONTAL_ALIGNMENT_CENTER and is_equal_approx(button_rect.get_center().x, rect.get_center().x), "All Game Over content is horizontally centered at " + str(dimensions))
		_expect(description_rect.position.y >= heading_rect.end.y and button_rect.position.y >= description_rect.end.y and spacer.size_flags_vertical == Control.SIZE_EXPAND_FILL, "Title, description, spacer, and lower action follow the intended vertical order at " + str(dimensions))
		_expect(button.custom_minimum_size.y >= 48.0 and button_rect.end.y <= rect.end.y - 8.0, "Return action retains a touch-friendly target and balanced lower padding at " + str(dimensions))
		_expect(panel.get_theme_stylebox("panel") == old_style and state.playtime_limit_minutes == old_minutes, "Timeout original style and time duration preserved")
		_expect(rect.get_area() < viewport.x * viewport.y * 0.28, "Timeout occupies a modest viewport area")
		observed.append({"role":"Timeout", "requested_window":str(dimensions), "actual_window":str(get_window().size), "viewport":str(viewport), "panel":str(rect), "heading_font":heading.get_theme_font_size("font_size")})
		await _capture_ui("timeout-" + str(dimensions.x))
	await _click_control(button)
	var deadline := Time.get_ticks_msec() + 3000
	while (get_tree().current_scene == null or get_tree().current_scene.scene_file_path != "res://scenes/main_menu.tscn") and Time.get_ticks_msec() < deadline:
		await _frames(2)
	_expect(not get_tree().paused and get_tree().current_scene.scene_file_path == "res://scenes/main_menu.tscn", "Timeout real Return click unpauses and reaches Main Menu")

func _capture_ui(label: String) -> void:
	if _is_headless_runtime():
		# Layout assertions still run in CI; actual screenshots require a renderer.
		await get_tree().process_frame
		print("UI_CAPTURE_SKIPPED=headless label=" + label)
		return
	if await _wait_for_rendered_frame():
		var screenshot_path := "user://qa_test_artifacts/map-ui-%s-%s.png" % [_ui_run_id, label]
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(screenshot_path).get_base_dir())
		get_viewport().get_texture().get_image().save_png(screenshot_path)
	else:
		print("UI_CAPTURE_SKIPPED=no-rendered-frame label=" + label)
