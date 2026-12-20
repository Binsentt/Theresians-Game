extends Node

class OfflineQuestions extends Node:
	signal questions_loaded(count: int)
	var cursor := 0

	func load_questions() -> void:
		call_deferred("_emit_loaded")

	func _emit_loaded() -> void:
		questions_loaded.emit(1)

	func get_questions() -> Array[Dictionary]:
		return [_question()]

	func get_question() -> Dictionary:
		return _question()

	func _question() -> Dictionary:
		return {"id": "escape-qa-question", "question": "2 + 2 = ?", "choices": ["4", "3", "5", "6"], "correct": 0}


const BATTLE_SCENE := preload("res://Battle/Battle-Enemy/male_vs_bandit.tscn")
const QUESTION_PROVIDER_NAME := "QuestionProvider"

var _checks := 0
var _failures: Array[String] = []
var _provider: OfflineQuestions
var _battle: Node


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	if not HttpApi.is_local_qa_profile_active():
		_fail("Refusing to run battle escape test without a local-only API profile")
		_finish()
		return
	var quest_ui_source := FileAccess.get_file_as_string("res://world/QuestUI.gd")
	var oakleaf_source := FileAccess.get_file_as_string("res://scripts/oakleaf_battle_encounter.gd")
	_check(quest_ui_source.contains("\"escape_allowed\": GameState.current_task_index == 2"), "regular QuestUI bandit entry initializes the escape eligibility flag")
	var first_battle_result := quest_ui_source.find("var battle_won: bool = await battle_scene.battle_finished")
	var escape_handler := quest_ui_source.find("GameState.record_encounter_escape()", first_battle_result)
	var loss_handler := quest_ui_source.find("GameState.record_encounter_loss()", first_battle_result)
	_check(first_battle_result >= 0 and escape_handler > first_battle_result and loss_handler > escape_handler, "first Oakleaf escape is handled before loss accounting")
	_check(oakleaf_source.contains("\"escape_allowed\": not String(_route.get(\"encounter_id\", \"\")).ends_with(\"boss_bandit\")"), "Oakleaf battle entry keeps boss and mandatory encounters escape-restricted")
	var existing_provider := get_tree().root.get_node_or_null(QUESTION_PROVIDER_NAME)
	if existing_provider != null:
		existing_provider.free()
	_provider = OfflineQuestions.new()
	_provider.name = QUESTION_PROVIDER_NAME
	get_tree().root.add_child(_provider)
	var player := Node2D.new()
	player.name = "EscapeQaPlayer"
	player.add_to_group("player_character")
	add_child(player)
	player.global_position = Vector2(120.0, 220.0)
	GameState.current_scene_path = scene_file_path
	GameState.set_mode(GameState.GameMode.EXPLORATION)
	GameState.current_task_index = 3
	GameState.current_quest = GameState.get_current_quest_text()
	var initial_quest_index := GameState.current_task_index
	var initial_correct := GameState.correct_answers
	var initial_incorrect := GameState.incorrect_answers

	GameState.begin_encounter({"encounter_id": "escape-qa-mandatory", "source_scene_path": scene_file_path, "source_position": player.global_position, "quest_checkpoint": initial_quest_index, "escape_allowed": false})
	_battle = BATTLE_SCENE.instantiate()
	add_child(_battle)
	GameState.begin_battle(_battle)
	await _wait_for_question()
	_check(_battle.get_node_or_null("CanvasLayer/EscapeBattleButton") == null, "mandatory encounters have no Run control")
	_battle.queue_free()
	GameState.end_battle()
	GameState.encounter_context.clear()
	await get_tree().process_frame

	GameState.begin_encounter({"encounter_id": "oakleaf_bandits2", "source_scene_path": scene_file_path, "source_position": player.global_position, "quest_checkpoint": initial_quest_index, "escape_allowed": true})
	_battle = BATTLE_SCENE.instantiate()
	add_child(_battle)
	GameState.begin_battle(_battle)
	await _wait_for_question()
	var run_button := _battle.get_node_or_null("CanvasLayer/EscapeBattleButton") as Button
	_check(run_button != null and run_button.visible and not run_button.disabled, "eligible regular bandit encounter exposes a touchable Run button")
	if run_button != null:
		_check(run_button.text == "RUN", "Run control uses the compact label")
		_check(run_button.custom_minimum_size == Vector2(72.0, 72.0) and run_button.size == Vector2(72.0, 72.0), "RUN is a compact touch-friendly circular control")
		var run_style := run_button.get_theme_stylebox("normal") as StyleBoxFlat
		_check(run_style != null and run_style.corner_radius_top_left == 36 and run_style.corner_radius_top_right == 36 and run_style.corner_radius_bottom_left == 36 and run_style.corner_radius_bottom_right == 36, "RUN has the original gold-bordered circular game style")
		var timer := _battle.get_node("QuestionCountdown") as Timer
		var original_question_id := String(_battle.get("_current_question_data").get("id", ""))
		var health := int(_battle.get_node("PlayerHealth").get("health"))
		run_button.pressed.emit()
		await get_tree().process_frame
		var dialog := _battle.get_node_or_null("CanvasLayer/EscapeConfirmation") as ConfirmationDialog
		_check(dialog != null and dialog.visible, "Run opens a confirmation instead of exiting immediately")
		if dialog != null:
			_check(dialog.unresizable and dialog.borderless and dialog.transient and dialog.mode == Window.MODE_WINDOWED, "RUN confirmation is fixed-size without native move or resize chrome")
			await get_tree().process_frame
			var yes_rect := dialog.get_ok_button().get_global_rect()
			var no_rect := dialog.get_cancel_button().get_global_rect()
			print("ESCAPE_CONFIRM_BUTTON_GEOMETRY yes=%s min=%s combined=%s parent=%s parent_size=%s no=%s min=%s combined=%s parent=%s parent_size=%s" % [yes_rect.size, dialog.get_ok_button().custom_minimum_size, dialog.get_ok_button().get_combined_minimum_size(), dialog.get_ok_button().get_parent().get_class(), dialog.get_ok_button().get_parent().size, no_rect.size, dialog.get_cancel_button().custom_minimum_size, dialog.get_cancel_button().get_combined_minimum_size(), dialog.get_cancel_button().get_parent().get_class(), dialog.get_cancel_button().get_parent().size])
			_check(yes_rect.size.x >= 130.0 and yes_rect.size.y >= 42.0 and no_rect.size.x >= 130.0 and no_rect.size.y >= 42.0, "YES and NO confirmation buttons meet their compact touch target sizes")
		_check(timer != null and (timer.paused or timer.is_stopped()), "question timer is paused while the escape confirmation is open")
		if dialog != null:
			await _capture_dialog_screenshot(dialog, "leave_battle_confirmation.png")
			_check(dialog.get_theme_stylebox("titlebar") is StyleBoxFlat and dialog.get_theme_stylebox("titlebar_selected") is StyleBoxFlat, "Leave Battle titlebar uses the compact fantasy theme instead of the engine gray bar")
			_check(dialog.get_ok_button().text == "YES" and dialog.get_cancel_button().text == "NO", "Leave Battle actions use the approved concise YES/NO labels")
			var leave_yes_style := dialog.get_ok_button().get_theme_stylebox("normal") as StyleBoxFlat
			var leave_no_style := dialog.get_cancel_button().get_theme_stylebox("normal") as StyleBoxFlat
			_check(leave_yes_style != null and leave_no_style != null and leave_yes_style.border_width_left == 3 and leave_no_style.border_width_left == 3 and leave_yes_style.border_color.is_equal_approx(Color("#f2d273")) and leave_no_style.border_color.is_equal_approx(Color("#f2d273")), "Both confirmation actions use gold-bordered fantasy button styles")
			var leave_focus_style := dialog.get_ok_button().get_theme_stylebox("focus") as StyleBoxFlat
			_check(leave_focus_style != null and leave_focus_style.border_color.is_equal_approx(Color("#f2d273")), "Keyboard focus also uses a visible gold outline")
			_check(dialog.get_ok_button().get_theme_font("font") == load("res://Font/PressStart2P.ttf") and dialog.get_cancel_button().get_theme_font("font") == load("res://Font/PressStart2P.ttf"), "Both confirmation actions retain the original pixel font")
			_check(dialog.get_label().horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and dialog.close_requested.is_connected(Callable(_battle, "_on_escape_battle_cancelled")), "Leave Battle prompt is centered and window close follows the safe cancel path")
			dialog.canceled.emit()
			await get_tree().process_frame
			_check(not dialog.visible and timer != null and not timer.paused and bool(_battle.get("_question_active")), "Cancel resumes the same running battle")
			_check(String(_battle.get("_current_question_data").get("id", "")) == original_question_id, "Cancel retains the current question rather than rerolling it")
			_check(int(_battle.get_node("PlayerHealth").get("health")) == health, "Cancel causes no health or reward change")
			run_button.pressed.emit()
			await get_tree().process_frame
			_check(dialog.visible, "Run confirmation can be opened again after Cancel")
			dialog.confirmed.emit()
			await get_tree().process_frame
			await get_tree().process_frame
			_check(bool(_battle.call("was_escaped_by_player")), "Confirm marks the terminal result as an escape")
			_check(not bool(_battle.get("_question_active")) and timer.is_stopped(), "Confirmed escape stops the question timer and callback path")
			_check(not bool(_battle.get("_battle_finished_emitted")) or bool(_battle.call("was_escaped_by_player")), "Escape follows the single terminal battle-completion path")
			var escape_result: Dictionary = GameState.record_encounter_escape()
			_check(bool(escape_result.get("success", false)) and String(escape_result.get("action", "")) == "escaped", "GameState accepts an explicitly permitted escape")
			_check(GameState.current_task_index == initial_quest_index, "Escape does not advance or reset the quest checkpoint")
			_check(int(GameState.encounter_context.get("retry_count", -1)) == 0, "Escape does not count as a defeat or retry")
			_check(GameState.encounter_context.get("encounter_id") == "oakleaf_bandits2", "Encounter context remains available for a later re-entry")
			_check(GameState.correct_answers == initial_correct and GameState.incorrect_answers == initial_incorrect, "Escape grants no answer, XP, or defeat credit")
			_check(int(_battle.get_node("PlayerHealth").get("health")) == health, "Escape preserves current HP")
			_check(not GameState.battle_active and GameState.get_mode() == GameState.GameMode.EXPLORATION, "Escape returns gameplay controls to exploration mode")
			_check(player.global_position.is_equal_approx(Vector2(120.0, 220.0)), "Escape restores the source-world return position")
	_battle.queue_free()
	await get_tree().process_frame
	_finish()


func _wait_for_question() -> void:
	var deadline := Time.get_ticks_msec() + 4000
	while _battle != null and not bool(_battle.get("_question_active")) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_battle != null and bool(_battle.get("_question_active")), "battle presents a synthetic offline question without external requests")


func _click(control: Control) -> void:
	var position := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = position
	Input.parse_input_event(motion)
	await get_tree().process_frame
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = position
	press.pressed = true
	Input.parse_input_event(press)
	await get_tree().process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = position
	release.pressed = false
	Input.parse_input_event(release)
	await get_tree().process_frame


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_fail(description)


func _fail(description: String) -> void:
	_failures.append(description)
	printerr("FAIL: " + description)


func _finish() -> void:
	# Battle initialization starts the shared background track. Let the real
	# MusicManager stop and release its stream before the short-lived test exits,
	# so the ObjectDB leak check reports game/test leaks rather than live audio.
	var music_manager := get_node_or_null("/root/MusicManager")
	if music_manager != null and music_manager.has_method("stop_music"):
		music_manager.call("stop_music")
		await get_tree().create_timer(0.75).timeout
	if _failures.is_empty():
		print("BATTLE_ESCAPE_REGRESSION_TEST passed=%d failed=0" % _checks)
		get_tree().quit(0)
		return
	print("BATTLE_ESCAPE_REGRESSION_TEST passed=%d failed=%d" % [_checks - _failures.size(), _failures.size()])
	get_tree().quit(1)


func _capture_dialog_screenshot(dialog: ConfirmationDialog, file_name: String) -> void:
	if DisplayServer.get_name() == "headless" or OS.get_environment("DIALOG_QA_CAPTURE") != "1":
		return
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var output_path := "user://qa_test_artifacts/" + file_name
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_path).get_base_dir())
	var texture := dialog.get_texture()
	if texture != null:
		_check(texture.get_image().save_png(output_path) == OK, "Actual runtime dialog screenshot saved: %s" % file_name)
