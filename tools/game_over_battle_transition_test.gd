extends Node2D

const WORLD_SCENE := preload("res://scenes/oak_leaf_village.tscn")
const EXIT_REMOTE_STUB := preload("res://tools/settings_exit_wait_remote_stub.gd")
const SCREENSHOT_PATH := "user://qa_test_artifacts/game_over_yes_no.png"
const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"


class QuestionProviderNoop extends Node:
	func prefetch_questions(_scope: Dictionary, _refresh: bool = false) -> Dictionary:
		return {"successful": false, "count": 0, "questions": []}

	func get_questions() -> Array[Dictionary]:
		return []

	func get_question() -> Dictionary:
		return {}


var _checks := 0
var _failures: Array[String] = []
var _save_directory := ""
var _previous_save_directory := ""
var _remote_sync: Node
var _original_remote_script: Script


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	if not HttpApi.is_local_qa_profile_active():
		push_error("Refusing Game Over UI test outside the isolated local QA profile.")
		get_tree().quit(1)
		return
	_promote_to_root()
	HttpApi.enable_local_qa_mode("http://127.0.0.1:5000")
	RemoteSync.enable_local_qa_mode()
	# Gameplay-scene entry ordinarily prefetches Oakleaf questions. Keep this
	# UI/lifecycle test fully offline so an abandoned localhost HTTP request
	# cannot leave an async QuestionProvider state alive at test shutdown.
	var existing_question_provider := get_node_or_null("/root/QuestionProvider")
	if existing_question_provider != null:
		get_tree().root.remove_child(existing_question_provider)
		existing_question_provider.free()
	var test_question_provider := QuestionProviderNoop.new()
	test_question_provider.name = "QuestionProvider"
	get_tree().root.add_child(test_question_provider)
	_remote_sync = get_node("/root/RemoteSync")
	_original_remote_script = _remote_sync.get_script()
	_previous_save_directory = GameState.get_save_directory()
	_save_directory = "user://qa_local_saves/game_over_buttons_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var absolute_save_directory := ProjectSettings.globalize_path(_save_directory)
	_check(not DirAccess.dir_exists_absolute(absolute_save_directory), "Game Over button flow refuses to reuse an existing synthetic save directory")
	if DirAccess.make_dir_recursive_absolute(absolute_save_directory) != OK:
		_failures.append("Could not create the isolated Game Over button save directory")
		await _finish()
		return
	GameState.set("_save_directory", _save_directory)
	GameState.start_new_game({
		"student_id": "88001001",
		"parent_id": "880101",
		"player_name": "QA Student",
		"grade_level": "Grade 1",
	}, false)
	GameState.complete_tutorial_activity()
	GameState.playtime_authorized = true
	GameState.current_lives = GameState.max_lives
	# Oakleaf's safe Game Over respawn is selected for the active bandit quest,
	# not for the opening tutorial tasks (which intentionally return indoors).
	GameState.current_task_index = 3
	GameState.capture_runtime(WORLD_SCENE.resource_path, Vector2(710.0, 292.0))
	GameState.configure_playtime_allowance({
		"daily_limit_minutes": 60,
		"remaining_seconds": 2820.0,
		"can_play": true,
	}, true)
	var starting_daily_seconds := GameState.playtime_remaining_seconds
	_check(not GameState.save_checkpoint().is_empty(), "Game Over button flow begins from its own hidden checkpoint")
	GameState.set_mode(GameState.GameMode.EXPLORATION)
	var world := WORLD_SCENE.instantiate() as Node2D
	get_tree().root.add_child(world)
	get_tree().current_scene = world
	# Production scene changes set current_scene before the gameplay host's
	# _ready() runs. This fixture adds the map manually so it can retain its
	# harness node; invoke the same host setup after assigning current_scene.
	world.call("_ensure_hud")
	world.call("_ensure_mobile_controls")
	await get_tree().process_frame
	await get_tree().process_frame
	var hud := world.get_node("GameHUD")
	var overlay := hud.get_node("GameOverOverlay") as Control
	_check(not overlay.visible, "Game Over overlay starts hidden")
	for attempt in range(GameState.MAX_ENCOUNTER_LOSSES):
		GameState.begin_encounter({
			"encounter_id": "qa-first-bandit-loss",
			"source_scene_path": WORLD_SCENE.resource_path,
			"source_position": Vector2(100, 100),
			"quest_checkpoint": 3,
			"escape_allowed": true,
		})
		if attempt == 0:
			GameState.lose_life(1)
			_check(not overlay.visible, "Battle damage does not replace the world before encounter cleanup")
		var result := GameState.record_encounter_loss()
		_check(bool(result.get("game_over", false)) == (attempt == GameState.MAX_ENCOUNTER_LOSSES - 1), "Terminal overlay follows the configured encounter loss count")
	await get_tree().process_frame
	await get_tree().process_frame
	_check(overlay.visible and world.visible and world.is_visible_in_tree(), "Terminal defeat keeps the actual gameplay world under the modal")
	var panel := hud.get_node("GameOverOverlay/PanelContainer") as PanelContainer
	var content := panel.get_node("VBoxContainer") as VBoxContainer
	var title := content.get_node("Label") as Label
	var description := content.get_node("Description") as Label
	var yes := content.get_node("ButtonsRow/YesButton") as Button
	var no := content.get_node("ButtonsRow/NoButton") as Button
	_check(title.text == "GAME OVER", "Game Over title uses the approved copy")
	_check(description.text == "Do you want to try again?", "Game Over prompt uses the final owner-approved copy")
	_check(yes.visible and not yes.disabled and yes.text == "YES", "YES retry action is visible and enabled")
	_check(no.visible and not no.disabled and no.text == "NO", "NO menu action is visible and enabled")
	_check(yes.pressed.is_connected(Callable(hud, "_on_yes_button_pressed")), "YES is connected to checkpoint retry")
	_check(no.pressed.is_connected(Callable(hud, "_on_no_button_pressed")), "NO is connected to Main Menu exit")
	_check(yes.get_global_rect().size.y >= 48.0 and no.get_global_rect().size.y >= 48.0, "Both rendered actions meet the minimum touch-target height")
	_check(panel.size.x <= 340.0 and panel.size.y <= 170.0, "Game Over panel retains the compact historical proportions")
	_check(panel.get_global_rect().get_center().distance_to(get_viewport_rect().size * 0.5) < 2.0, "Game Over panel is centered in the viewport")
	_check(not yes.get_global_rect().intersects(no.get_global_rect()), "YES and NO touch targets do not overlap")
	_check(panel.get_global_rect().encloses(yes.get_global_rect()) and panel.get_global_rect().encloses(no.get_global_rect()), "Both touch targets remain inside the panel")
	var backdrop := hud.get_node("GameOverOverlay/ColorRect") as ColorRect
	_check(backdrop.color.a >= 0.6 and overlay.z_index > 0, "Gameplay remains dimmed behind the modal")
	if DisplayServer.get_name() == "headless":
		# CI has no rendered window. Keep the behavioral and geometry assertions,
		# but do not wait for frame_post_draw, which is not guaranteed in headless
		# mode. Windowed QA still captures the actual runtime panel below.
		await get_tree().process_frame
		print("UI_CAPTURE_SKIPPED=headless label=game-over")
	else:
		await RenderingServer.frame_post_draw
		var artifact_dir := ProjectSettings.globalize_path("user://qa_test_artifacts")
		DirAccess.make_dir_recursive_absolute(artifact_dir)
		var screenshot_result := get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(SCREENSHOT_PATH))
		_check(screenshot_result == OK, "Actual windowed Game Over screenshot is saved")
		print("GAME_OVER_SCREENSHOT=" + ProjectSettings.globalize_path(SCREENSHOT_PATH))
	# The daily-limit modal intentionally has no retry action. It preserves the
	# single safe return path after the autosave and server-side session close.
	overlay.visible = false
	InputManager.unlock_input("game_over")
	hud.call("_on_time_limit_reached")
	await get_tree().process_frame
	_check(overlay.visible, "Daily playtime limit presents its blocking modal")
	_check(not yes.visible and no.visible and no.text == "RETURN TO MAIN MENU", "Daily limit keeps one explicit Main Menu action and cannot restart play")
	_check(not no.disabled, "Daily-limit return remains touchable")

	# Exercise both real button signals through the production handlers while the
	# fixture is synthetic, local-only, and isolated from the owner's save data.
	overlay.visible = false
	InputManager.unlock_input("daily_time_limit")
	GameState.playtime_authorized = true
	GameState.game_over.emit()
	await get_tree().process_frame
	yes.pressed.emit()
	await _wait_for_scene(WORLD_SCENE.resource_path, 90)
	_check(get_tree().current_scene != null and get_tree().current_scene.scene_file_path == WORLD_SCENE.resource_path,
		"Pressing YES reloads the saved gameplay checkpoint")
	_check(GameState.student_id == "88001001" and GameState.parent_id == "880101", "YES retry preserves the authenticated Student/Parent identity")
	_check(GameState.current_task_index == 3 and GameState.current_lives == 3, "YES retry resumes the active Oakleaf bandit checkpoint with three hearts")
	_check(GameState.playtime_remaining_seconds <= starting_daily_seconds and GameState.playtime_remaining_seconds > starting_daily_seconds - 5.0,
		"YES retry preserves server-authorized daily playtime instead of resetting it")
	_check(GameState.list_saves().is_empty(), "YES retry does not create or replace a manual save")

	var resumed_world := get_tree().current_scene
	for attempt in range(GameState.MAX_ENCOUNTER_LOSSES):
		GameState.begin_encounter({
			"encounter_id": "qa-game-over-no",
			"source_scene_path": WORLD_SCENE.resource_path,
			"source_position": Vector2(710.0, 292.0),
			"quest_checkpoint": 3,
			"escape_allowed": true,
		})
		GameState.record_encounter_loss()
	var resumed_hud := resumed_world.get_node_or_null("GameHUD") if resumed_world != null else null
	var resumed_overlay := resumed_hud.get_node_or_null("GameOverOverlay") as Control if resumed_hud != null else null
	var resumed_no := resumed_hud.get_node_or_null("GameOverOverlay/PanelContainer/VBoxContainer/ButtonsRow/NoButton") as Button if resumed_hud != null else null
	_check(resumed_overlay != null and resumed_overlay.visible and resumed_no != null and resumed_no.visible,
		"A later synthetic defeat presents the real NO action again")
	_remote_sync.set_script(EXIT_REMOTE_STUB)
	if resumed_no != null:
		resumed_no.pressed.emit()
	await _wait_for_scene(MAIN_MENU_SCENE, 90)
	_check(get_tree().current_scene != null and get_tree().current_scene.scene_file_path == MAIN_MENU_SCENE,
		"Pressing NO returns to the Main Menu")
	_check(int(_remote_sync.get("request_count")) == 1, "NO closes the synthetic Screen Time session exactly once without network access")
	_check(GameState.playtime_remaining_seconds <= starting_daily_seconds and GameState.playtime_remaining_seconds > starting_daily_seconds - 5.0,
		"NO preserves the consumed daily playtime allowance")
	_check(GameState.list_saves().is_empty(), "NO leaves manual save slots untouched")
	_check(await _wait_for_notifications_idle(7.0), "Game Over test drains quest notification timers before shutdown")
	get_tree().paused = false
	for failure in _failures:
		push_error(failure)
	print("GAME_OVER_BATTLE_TRANSITION_TEST passed=%d failed=%d" % [_checks - _failures.size(), _failures.size()])
	await _finish()


func _promote_to_root() -> void:
	var tree := get_tree()
	var current_parent := get_parent()
	if current_parent != null and current_parent != tree.root:
		current_parent.remove_child(self)
		tree.root.add_child(self)
	tree.current_scene = null


func _wait_for_scene(scene_path: String, max_frames: int) -> void:
	for _frame in max_frames:
		var current := get_tree().current_scene
		if current != null and current.scene_file_path == scene_path:
			await get_tree().process_frame
			return
		await get_tree().process_frame


func _wait_for_notifications_idle(timeout_seconds: float) -> bool:
	var manager := get_node_or_null("/root/QuestNotificationManager")
	if manager == null:
		return true
	var deadline := Time.get_ticks_msec() + int(timeout_seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if String(manager.call("get_active_notification_key")) == "" \
				and int(manager.call("get_pending_notification_count")) == 0:
			await get_tree().process_frame
			if String(manager.call("get_active_notification_key")) == "" \
					and int(manager.call("get_pending_notification_count")) == 0:
				return true
		await get_tree().process_frame
	return false


func _finish() -> void:
	if is_instance_valid(_remote_sync) and _original_remote_script != null:
		_remote_sync.set_script(_original_remote_script)
	if not _save_directory.is_empty():
		var absolute_directory := ProjectSettings.globalize_path(_save_directory)
		if DirAccess.dir_exists_absolute(absolute_directory):
			for filename in DirAccess.get_files_at(absolute_directory):
				DirAccess.remove_absolute(absolute_directory.path_join(filename))
			DirAccess.remove_absolute(absolute_directory)
	if not _previous_save_directory.is_empty():
		GameState.set("_save_directory", _previous_save_directory)
	# This transition regression does not validate audio. Stop the scene watcher
	# and release its MP3 playback before exiting the isolated test process.
	await _release_test_music()
	get_tree().call_deferred("quit", 0 if _failures.is_empty() else 1)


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
	await get_tree().create_timer(0.25).timeout


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
