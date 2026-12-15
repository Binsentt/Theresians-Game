extends Node

const HUD_SCENE := preload("res://ui/game_hud.tscn")

var _passes := 0
var _failures: Array[String] = []
var _reward_signal_count := 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var http := get_tree().root.get_node_or_null("HttpApi")
	var remote_sync := get_tree().root.get_node_or_null("RemoteSync")
	_expect(http != null and http.has_method("is_local_qa_mode") and bool(http.call("is_local_qa_mode")), "Progression test uses the local-only API profile.")
	_expect(remote_sync != null and bool(remote_sync.get("local_qa_only")), "Progression test disables remote writes.")
	if not _failures.is_empty():
		await _finish()
		return

	GameState.experience_changed.connect(_capture_experience_change)
	GameState._reset_experience_progress()
	_expect(GameState.player_level == 1 and GameState.experience_points == 0, "New progression starts at Level 1 with 0 EXP.")
	_expect(GameState.get_experience_required_for_next_level() == 100, "Level 1 to Level 2 requires 100 EXP.")
	_expect(not bool(GameState.record_quiz_answer_experience(false, "answer:1").get("awarded", false)), "Wrong answers award zero EXP.")
	_expect(GameState.experience_points == 0 and not GameState.experience_reward_event_ids.has("answer:1"), "Wrong answers do not consume a reward event.")
	_expect(bool(GameState.record_quiz_answer_experience(true, "answer:1").get("awarded", false)), "Correct answers award EXP.")
	_expect(GameState.experience_points == 10, "A correct answer awards exactly 10 EXP.")
	_expect(not bool(GameState.record_quiz_answer_experience(true, "answer:1").get("awarded", false)), "A repeated answer event cannot award EXP twice.")
	_expect(GameState.experience_points == 10 and _reward_signal_count == 1, "Duplicate answers emit no second reward or level-up signal.")

	var signal_count_before_level_up := _reward_signal_count
	var level_two := GameState.award_experience_once("qa:level-two", 90, "test")
	_expect(GameState.player_level == 2 and GameState.experience_points == 0, "The first threshold carries cleanly into Level 2.")
	_expect(GameState.get_experience_required_for_next_level() == 150 and level_two.get("levels_gained", []) == [2], "Level 2 requires 150 EXP and reports one level-up.")
	var signal_count_after_level_up := _reward_signal_count
	GameState.award_experience_once("qa:level-two", 90, "test")
	_expect(signal_count_after_level_up == signal_count_before_level_up + 1 and _reward_signal_count == signal_count_after_level_up, "A repeated level-up event emits no second notification-driving reward signal.")
	GameState.award_experience_once("qa:level-three-carry", 160, "test")
	_expect(GameState.player_level == 3 and GameState.experience_points == 10, "Excess EXP carries across the 150-point Level 2 threshold.")
	_expect(GameState.get_experience_required_for_next_level() == 200, "Level 3 requires 200 EXP.")
	GameState.award_experience_once("qa:level-four", 190, "test")
	_expect(GameState.player_level == 4 and GameState.experience_points == 0 and GameState.get_experience_required_for_next_level() == 250, "Level 4 requires 250 EXP after a clean threshold crossing.")
	GameState.award_experience_once("qa:level-five", 250, "test")
	_expect(GameState.player_level == 5 and GameState.experience_points == 0 and GameState.get_experience_required_for_next_level() == 300, "The next-level requirement increases by 50 for Level 5.")
	GameState.award_experience_once("qa:level-six-carry", 301, "test")
	_expect(GameState.player_level == 6 and GameState.experience_points == 1 and GameState.get_experience_required_for_next_level() == 350, "Level 6 progression carries 1 excess EXP and raises the next requirement to 350.")

	GameState._reset_experience_progress()
	GameState.current_task_index = 2
	GameState.oakleaf_defeated_bandits.clear()
	for encounter_id in GameState.OAKLEAF_BANDIT_IDS:
		GameState.oakleaf_defeated_bandits[encounter_id] = false
	var bandit_result: Dictionary = GameState._record_oakleaf_encounter_victory("oakleaf_bandits1", false)
	_expect(bool(bandit_result.get("changed", false)) and GameState.experience_points == 25, "A newly defeated Oakleaf bandit awards exactly 25 EXP.")
	var duplicate_bandit: Dictionary = GameState._record_oakleaf_encounter_victory("oakleaf_bandits1", false)
	_expect(not bool(duplicate_bandit.get("changed", false)) and GameState.experience_points == 25, "A defeated bandit cannot be rewarded twice.")

	GameState._reset_experience_progress()
	GameState._completed_player_facing_tasks.clear()
	GameState.historical_replay_mode = false
	var quest_event_id := "qa:quest-complete:%d" % Time.get_ticks_usec()
	GameState._record_player_facing_completion(quest_event_id)
	GameState._record_player_facing_completion(quest_event_id)
	_expect(GameState.player_level == 2 and GameState.experience_points == 0, "A completed player-facing quest awards exactly 100 EXP once and carries the level threshold.")

	GameState._reset_experience_progress()
	GameState.current_task_index = GameState.FINAL_TEACHER_TASK_INDEX
	GameState.return_to_city_stage = 2
	GameState.final_teacher_defeated = false
	GameState.journey_complete = false
	var achievement_result: Dictionary = GameState.record_progression_encounter_victory("final_teacher", false)
	_expect(String(achievement_result.get("action", "")) == "journey_complete" and GameState.player_level == 2 and GameState.experience_points == 50, "Completing the final quest (+100) and unlocking Math Champion (+50) both award once with carried EXP.")
	_expect(GameState.experience_reward_event_ids.has("quest:final-teacher") and GameState.experience_reward_event_ids.has("achievement:math-champion"), "Final quest and achievement have distinct persisted reward events.")
	var duplicate_achievement: Dictionary = GameState.record_progression_encounter_victory("final_teacher", false)
	_expect(not bool(duplicate_achievement.get("changed", false)) and GameState.experience_points == 50, "The Math Champion achievement cannot be awarded twice.")

	_exercise_save_compatibility()
	await _exercise_hud()
	if GameState.experience_changed.is_connected(_capture_experience_change):
		GameState.experience_changed.disconnect(_capture_experience_change)
	await _finish()


func _exercise_save_compatibility() -> void:
	GameState._reset_experience_progress()
	GameState.award_experience_once("qa:persisted-event", 242, "test")
	var saved_level := GameState.player_level
	var saved_experience := GameState.experience_points
	var saved_data := GameState.build_save_data()
	saved_data["save_kind"] = "manual"
	saved_data["manual_save_sequence"] = 1
	_expect(saved_data.has("player_level") and saved_data.has("experience_points") and saved_data.has("experience_reward_event_ids"), "Standard save payload persists level, EXP, and reward history.")
	_expect(GameState.call("_is_authoritative_manual_snapshot", saved_data), "Optional EXP fields do not break the existing authoritative manual-save contract.")
	var json_roundtrip: Variant = JSON.parse_string(JSON.stringify(saved_data))
	_expect(json_roundtrip is Dictionary, "Saved progression survives JSON serialization.")
	GameState._reset_experience_progress()
	GameState.apply_save_data(json_roundtrip, false)
	_expect(GameState.player_level == saved_level and GameState.experience_points == saved_experience, "Save/load restores the exact level and carried EXP.")
	_expect(GameState.experience_reward_event_ids.has("qa:persisted-event"), "Save/load restores duplicate-reward protection history.")
	var legacy_data: Dictionary = json_roundtrip.duplicate(true)
	legacy_data.erase("player_level")
	legacy_data.erase("experience_points")
	legacy_data.erase("experience_answer_sequence")
	legacy_data.erase("experience_reward_event_ids")
	_expect(GameState.call("_is_authoritative_manual_snapshot", legacy_data), "Legacy current-version saves without optional EXP fields remain valid.")
	GameState.apply_save_data(legacy_data, false)
	_expect(GameState.player_level == 1 and GameState.experience_points == 0, "Legacy saves without EXP safely default to Level 1 and 0 EXP.")
	_expect(GameState.SAVE_VERSION == 9, "Adding optional progression fields does not force a save-version migration.")
	_exercise_real_local_save_roundtrip()


func _exercise_real_local_save_roundtrip() -> void:
	GameState.enable_local_qa_mode()
	var synthetic_student_id := ""
	for attempt in range(100):
		var candidate := str(99000000 + (Time.get_ticks_usec() + attempt) % 999999)
		if not FileAccess.file_exists(GameState._get_current_student_save_path(candidate)) \
				and not FileAccess.file_exists(GameState._get_student_save_recovery_path(candidate)) \
				and not FileAccess.file_exists(GameState._get_manual_save_path(candidate, 1)):
			synthetic_student_id = candidate
			break
	_expect(not synthetic_student_id.is_empty(), "A unique synthetic local-save identity is available for persistence validation.")
	if synthetic_student_id.is_empty():
		return
	GameState.start_new_game({
		"student_id": synthetic_student_id,
		"parent_id": "999900",
		"player_name": "EXP QA Fixture",
		"grade_level": "Grade 1",
		"gender": "male",
	}, false)
	GameState.award_experience_once("qa:disk-save-roundtrip", 187, "test")
	var save_path := GameState.save_manual_game()
	_expect(not save_path.is_empty() and FileAccess.file_exists(save_path), "The standard manual-save workflow writes a synthetic local QA save.")
	if not save_path.is_empty() and FileAccess.file_exists(save_path):
		var disk_data: Dictionary = GameState._read_save_file(save_path)
		_expect(disk_data.has("player_level") and disk_data.has("experience_points"), "The on-disk manual save contains EXP progression fields.")
		var loaded_data: Dictionary = GameState.load_save(save_path, false)
		_expect(not loaded_data.is_empty() and GameState.player_level == 2 and GameState.experience_points == 87, "The standard manual-load workflow restores saved Level 2 / 87 EXP.")
		_expect(GameState.experience_reward_event_ids.has("qa:disk-save-roundtrip"), "The on-disk save preserves reward idempotency history.")
		_expect(GameState.delete_save(save_path), "The exact synthetic manual-save fixture is removed through the existing owned-save API.")
	var current_path := GameState._get_current_student_save_path(synthetic_student_id)
	if FileAccess.file_exists(current_path):
		var checkpoint_data: Dictionary = GameState._read_save_file(current_path)
		if String(checkpoint_data.get("student_id", "")) == synthetic_student_id:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(current_path))
	_expect(not FileAccess.file_exists(current_path), "Synthetic current-checkpoint fixture cleanup completed.")


func _exercise_hud() -> void:
	GameState._reset_experience_progress()
	var hud := HUD_SCENE.instantiate() as CanvasLayer
	hud.name = "ExperienceHudTest"
	get_tree().current_scene.add_child(hud)
	await get_tree().process_frame
	var panel := hud.get_node_or_null("ExperienceStatusPanel") as PanelContainer
	var level_label := hud.get_node_or_null("ExperienceStatusPanel/ExperienceStatusContent/ExperienceStatusLabels/LevelLabel") as Label
	var value_label := hud.get_node_or_null("ExperienceStatusPanel/ExperienceStatusContent/ExperienceStatusLabels/ExperienceValueLabel") as Label
	var bar := hud.get_node_or_null("ExperienceStatusPanel/ExperienceStatusContent/ExperienceProgressBar") as ProgressBar
	var gain := hud.get_node_or_null("ExperienceGainLabel") as Label
	_expect(panel != null and level_label != null and value_label != null and bar != null and gain != null, "Runtime HUD creates the Level/EXP card, progress bar, and gain animation label.")
	GameState.award_experience_once("qa:hud-gain", 10, "test")
	await get_tree().process_frame
	_expect(level_label != null and level_label.text == "LEVEL 1", "HUD displays the current level after an EXP reward.")
	_expect(value_label != null and value_label.text == "10/100 EXP", "HUD displays the exact current/required EXP.")
	_expect(bar != null and is_equal_approx(bar.max_value, 100.0), "HUD progress bar uses the next-level threshold.")
	_expect(gain != null and gain.visible and gain.text == "+10 EXP" and gain.size.x > 0.0, "EXP reward appears in a visible animated label.")
	if panel != null:
		_expect(Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).encloses(panel.get_global_rect()), "Runtime EXP panel stays inside the viewport.")
	hud.queue_free()
	await get_tree().process_frame


func _capture_experience_change(state: Dictionary) -> void:
	if String(state.get("type", "")) == "reward":
		_reward_signal_count += 1


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passes += 1
	else:
		_failures.append(description)


func _finish() -> void:
	var result := {"passed": _passes, "failed": _failures.size(), "failures": _failures}
	set_meta("experience_test_result", JSON.stringify(result))
	set_meta("experience_test_finished", true)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://qa_test_artifacts"))
	var path := "user://qa_test_artifacts/experience_progression_%d.json" % Time.get_ticks_usec()
	var report := FileAccess.open(path, FileAccess.WRITE)
	if report != null:
		report.store_string(JSON.stringify(result, "\t"))
		report.close()
	if _failures.is_empty():
		print("experience_progression_test: PASS (%d/%d)" % [_passes, _passes])
	else:
		for failure in _failures:
			push_error(failure)
		print("experience_progression_test: FAIL (%d/%d passed)" % [_passes, _passes + _failures.size()])
	# The GUI runner is also an automated test process: persist the result and
	# exit with its status instead of leaving a stale game instance open.
	await get_tree().create_timer(0.2).timeout
	get_tree().quit(0 if _failures.is_empty() else 1)
