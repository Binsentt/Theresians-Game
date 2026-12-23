extends Node

const VIEWPORTS := [
	Vector2i(1134, 509),
	Vector2i(1215, 545),
	Vector2i(1280, 720),
	Vector2i(1920, 1080),
]
const RESULT_PATH := "user://session_ux_layout_test_result.json"

var _checks: Array[Dictionary] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var http := get_node_or_null("/root/HttpApi")
	var remote := get_node_or_null("/root/RemoteSync")
	if http != null:
		_expect(bool(http.call("enable_local_qa_mode", "http://127.0.0.1:5000")), "QA test forces the API to loopback")
	if remote != null:
		remote.call("enable_local_qa_mode")
		_expect(bool(remote.get("local_qa_only")), "QA test disables production sync")

	var manager: Node = get_node_or_null("/root/QuestNotificationManager")
	var hud: Node = load("res://ui/game_hud.tscn").instantiate()
	add_child(hud)
	await get_tree().process_frame
	var settings := hud.get_node_or_null("Settings-Ingame") as Control
	var dialogue: Node = load("res://ui/progression_dialogue_overlay.tscn").instantiate()
	add_child(dialogue)
	await get_tree().process_frame
	# Keep the actual dialogue panel visible during every responsive capture. Its
	# authored 0.80 bottom anchor reserves the lower 20% for the mobile HUD.
	dialogue.call("show_lines", ["QA dialogue remains readable above the touch controls."], "QA Guide")
	await get_tree().process_frame

	for dimensions in VIEWPORTS:
		get_window().size = dimensions
		await get_tree().process_frame
		if DisplayServer.get_name() == "headless":
			await get_tree().process_frame
		else:
			await RenderingServer.frame_post_draw
		var viewport := get_viewport().get_visible_rect().size

		GameState.set_mode(GameState.GameMode.EXPLORATION)
		await manager.call("_show_event_panel", {
			"kind": "task_trigger", "title": "Task 2", "description": "Talk to the Teacher",
			"portrait_path": "res://Images/NPC.jpg", "accent": "blue",
		})
		var teacher_panel := manager.get_node("QuestNotificationLayer/TaskTriggerPanel") as Control
		var teacher_rect := teacher_panel.get_global_rect()
		_expect(absf(teacher_rect.get_center().x - viewport.x * 0.5) < 1.5, "Teacher task panel is horizontally centered at %s" % dimensions)
		_expect(absf(viewport.y - teacher_rect.end.y - 28.0) < 1.5, "Teacher task panel is bottom-positioned at %s" % dimensions)
		manager.call("_hide_all_panels_immediately")

		await manager.call("_show_event_panel", {
			"kind": "quest_updated", "title": "New Quest", "description": "Defeat All Bandits",
			"accent": "blue",
		})
		var toast := manager.get_node("QuestNotificationLayer/TaskCompletePanel") as Control
		var toast_rect := toast.get_global_rect()
		var quest_guide := hud.find_child("QuestGuide", true, false) as Control
		var clears_quest_guide := quest_guide == null or not quest_guide.is_visible_in_tree() \
				or toast_rect.position.y >= quest_guide.get_global_rect().end.y + 10.0
		_expect(clears_quest_guide, "Quest objective notification stays below the persistent Current Quest area at %s" % dimensions)
		_expect(toast.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Quest toast is nonblocking at %s" % dimensions)
		manager.call("_hide_all_panels_immediately")

		var dialogue_panel := dialogue.get_node("DialoguePanel") as Control
		var dialogue_rect := dialogue_panel.get_global_rect()
		_expect(absf(dialogue_rect.size.x / maxf(viewport.x, 1.0) - 0.67) <= 0.002, "Shared dialogue preserves its compact width and ACT clearance at %s" % dimensions)
		var dialogue_height_ratio := dialogue_rect.size.y / maxf(viewport.y, 1.0)
		var dialogue_bottom_margin_ratio := (viewport.y - dialogue_rect.end.y) / maxf(viewport.y, 1.0)
		print("SESSION_DIALOGUE_LAYOUT viewport=%s rect=%s height_ratio=%.4f bottom_margin_ratio=%.4f" % [str(dimensions), str(dialogue_rect), dialogue_height_ratio, dialogue_bottom_margin_ratio])
		if OS.get_environment("DIALOG_QA_CAPTURE") == "1" and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var screenshot_path := "user://qa_test_artifacts/session_dialogue_%dx%d.png" % [dimensions.x, dimensions.y]
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(screenshot_path).get_base_dir())
			var screenshot_texture := get_viewport().get_texture()
			if screenshot_texture != null:
				_expect(screenshot_texture.get_image().save_png(screenshot_path) == OK, "Actual full viewport dialogue screenshot is saved at %s" % dimensions)
		_expect(absf(dialogue_height_ratio - 0.20) <= 0.02, "Shared dialogue matches the approved fixed 20-percent panel height at %s" % dimensions)
		_expect(absf(dialogue_panel.anchor_bottom - 0.875) < 0.001 and dialogue_bottom_margin_ratio >= 0.12 and dialogue_bottom_margin_ratio <= 0.14, "Shared dialogue preserves its authored lower-HUD clearance within the aspect-kept canvas at %s (observed %.4f)" % [dimensions, dialogue_bottom_margin_ratio])

		hud.call("_on_time_limit_reached")
		var daily_panel := hud.get_node("GameOverOverlay/PanelContainer") as Control
		var daily_rect := daily_panel.get_global_rect()
		var daily_heading := daily_panel.get_node("VBoxContainer/Label") as Label
		var daily_description := daily_panel.get_node("VBoxContainer/Description") as Label
		_expect(daily_rect.get_center().distance_to(viewport * 0.5) < 2.0, "Daily-limit modal is centered at %s" % dimensions)
		_expect(daily_rect.size.x <= minf(460.0, viewport.x * 0.9), "Daily-limit modal remains compact at %s" % dimensions)
		_expect(daily_heading.text == "DAILY PLAYTIME COMPLETE" and daily_description.text.contains("progress has been saved"), "Daily-limit modal confirms autosave at %s" % dimensions)
		hud.get_node("GameOverOverlay").visible = false
		InputManager.unlock_input("daily_time_limit")

		settings.call("_on_exit_pressed")
		var exit_dialog := settings.get_node("ExitConfirmationDialog") as ConfirmationDialog
		_expect(exit_dialog.title == "Return to Main Menu?", "Return confirmation title is correct at %s" % dimensions)
		_expect(exit_dialog.dialog_text.contains("progress will be saved"), "Return confirmation explains save behavior at %s" % dimensions)
		_expect(exit_dialog.get_ok_button().text == "YES / RETURN" and exit_dialog.get_cancel_button().text == "NO / CANCEL", "Return confirmation exposes both actions at %s" % dimensions)
		_expect(exit_dialog.get_theme_stylebox("panel") is StyleBoxFlat, "Return confirmation uses the game-styled panel at %s" % dimensions)
		_expect(exit_dialog.get_theme_stylebox("titlebar") is StyleBoxFlat and exit_dialog.get_theme_stylebox("titlebar_selected") is StyleBoxFlat, "Return confirmation replaces the default titlebar at %s" % dimensions)
		_expect(exit_dialog.get_label().horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and exit_dialog.close_requested.is_connected(Callable(settings, "_on_exit_canceled")), "Return confirmation centers its prompt and safely handles window close at %s" % dimensions)
		var save_dialog := settings.get_node("SaveConfirmationDialog") as ConfirmationDialog
		_expect(save_dialog.get_theme_stylebox("titlebar") is StyleBoxFlat and save_dialog.get_label().horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER, "Save confirmation uses the fantasy titlebar and centered prompt at %s" % dimensions)
		_expect(save_dialog.close_requested.is_connected(Callable(settings, "_on_save_canceled")), "closing Save confirmation follows the cancel path at %s" % dimensions)
		settings.get_node("SettingsPopup").visible = true
		InputManager.lock_input("settings_pause")
		get_tree().paused = true
		settings.call("_on_exit_canceled")
		_expect(not exit_dialog.visible and not settings.get_node("SettingsPopup").visible and not get_tree().paused and not InputManager.is_input_locked(), "Cancel closes Settings and resumes gameplay without exiting at %s" % dimensions)

	var failed := _checks.filter(func(check: Dictionary) -> bool: return not bool(check.get("passed", false))).size()
	var result_file := FileAccess.open(RESULT_PATH, FileAccess.WRITE)
	if result_file != null:
		result_file.store_string(JSON.stringify({"passed": _checks.size() - failed, "failed": failed, "checks": _checks}))
		result_file.close()
	print("SESSION_UX_LAYOUT_TEST " + JSON.stringify({"passed": _checks.size() - failed, "failed": failed}))
	await get_tree().create_timer(1.0).timeout
	get_tree().quit(0 if failed == 0 else 1)


func _expect(condition: bool, label: String) -> void:
	_checks.append({"name": label, "passed": condition})
	if not condition:
		push_error(label)
