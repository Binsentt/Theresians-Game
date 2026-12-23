extends Node

const HUD_SCENE := preload("res://ui/game_hud.tscn")
const HUD_HOST_SCRIPT := preload("res://scripts/scene_hud_host.gd")
const MOBILE_CONTROLS_SCENE := preload("res://ui/mobile_controls.tscn")
const DIALOGUE_OVERLAY_SCENE := preload("res://ui/progression_dialogue_overlay.tscn")
const RUNTIME_MAP_CANVAS := preload("res://scripts/runtime_map_canvas.gd")
const TIME_HEADER_PATH := "TimeMargin/TimePanel/TimeContent/TimeHeader"
const TIME_LABEL_PATH := "TimeMargin/TimePanel/TimeContent/TimeLabel"
const QUEST_GUIDE_PATH := "QuestGuide"
const QUEST_HEADING_PATH := QUEST_GUIDE_PATH + "/QuestContent/HeadingRow/Heading"
const QUEST_LABEL_PATH := QUEST_GUIDE_PATH + "/QuestContent/QuestLabel"
const TIME_PANEL_RECT := Rect2(Vector2(14.0, 12.0), Vector2(164.0, 54.0))

var _failures: Array[String] = []
var _passes := 0
var _layout_observations: Dictionary = {}
var _qa_run_id := ""


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_qa_run_id = "%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://qa_test_artifacts"))
	var http := get_tree().root.get_node_or_null("HttpApi")
	var remote_sync := get_tree().root.get_node_or_null("RemoteSync")
	_expect(http != null and http.has_method("is_local_qa_mode") and bool(http.call("is_local_qa_mode")), "HUD runtime test selects the local-only API profile before autoload startup.")
	_expect(remote_sync != null and bool(remote_sync.get("local_qa_only")), "HUD runtime test disables telemetry and progress writes.")
	if not _failures.is_empty():
		await _finish()
		return

	var original_mode: Variant = GameState.get_mode()
	var original_task_index: int = GameState.current_task_index
	var original_quest: String = GameState.current_quest
	var original_journey_complete: bool = GameState.journey_complete
	var original_time_limit: int = GameState.playtime_limit_minutes
	var original_remaining_seconds: float = GameState.playtime_remaining_seconds
	GameState.journey_complete = false
	GameState.current_task_index = 1
	GameState.current_quest = GameState.get_current_quest_text()

	var hud := HUD_SCENE.instantiate() as CanvasLayer
	hud.name = "GameHUD"
	get_tree().current_scene.add_child(hud)
	var initial_guide := hud.get_node_or_null(QUEST_GUIDE_PATH) as Control
	if initial_guide != null:
		_layout_observations["after_add_child"] = _describe_quest_layout(hud, initial_guide)
	_expect(
		initial_guide != null and initial_guide.get_combined_minimum_size().y <= 100.0,
		"QuestGuide's first combined minimum stays compact at 1215x545 instead of measuring a one-pixel wrapped label"
	)
	var initial_label := hud.get_node_or_null(QUEST_LABEL_PATH) as Label
	_expect(
		initial_label != null and initial_label.size.x >= 400.0 and initial_label.size.y <= 20.0
			and initial_label.get_combined_minimum_size().y <= 20.0,
		"QuestLabel receives compact content-width/height bounds before its first wrapped minimum-size measurement"
	)
	await get_tree().process_frame
	if initial_guide != null:
		_layout_observations["after_first_frame"] = _describe_quest_layout(hud, initial_guide)
	_expect(initial_guide != null and initial_guide.size.y <= 100.0, "QuestGuide stays compact after its first runtime layout frame.")
	await get_tree().process_frame
	if initial_guide != null:
		_layout_observations["after_second_frame"] = _describe_quest_layout(hud, initial_guide)
	_expect(initial_guide != null and initial_guide.size.y <= 100.0, "Initial quest layout stays compact without a manual relayout.")

	_exercise_hud_structure(hud)
	await _exercise_enemy_marker_gating(hud)
	_exercise_experience_hud(hud)
	_exercise_time_display(hud)
	var default_snapshot_error := await _save_runtime_snapshot("user://qa_test_artifacts/game_hud_%s_default.png" % _qa_run_id)
	_expect_runtime_snapshot(default_snapshot_error, "default HUD snapshot is saved to a new disposable user:// QA path")
	await _exercise_quest_display(hud)
	await _exercise_responsive_layout(hud)
	await _exercise_notification_overlap(hud)
	await _exercise_hud_singleton()

	GameState.current_task_index = original_task_index
	GameState.current_quest = original_quest
	GameState.journey_complete = original_journey_complete
	GameState.playtime_limit_minutes = original_time_limit
	GameState.playtime_remaining_seconds = original_remaining_seconds
	GameState.set_mode(original_mode)

	hud.queue_free()
	await get_tree().process_frame
	await _finish()


func _exercise_hud_structure(hud: CanvasLayer) -> void:
	var time_panel := hud.get_node_or_null("TimeMargin/TimePanel") as PanelContainer
	var time_header := hud.get_node_or_null(TIME_HEADER_PATH) as Label
	var time_label := hud.get_node_or_null(TIME_LABEL_PATH) as Label
	var quest_guide := hud.get_node_or_null(QUEST_GUIDE_PATH) as PanelContainer
	var quest_heading := hud.get_node_or_null(QUEST_HEADING_PATH) as Label
	var quest_label := hud.get_node_or_null(QUEST_LABEL_PATH) as Label

	_expect(time_panel != null, "HUD provides the compact fantasy Time Left panel.")
	_expect(time_header != null and time_header.text == "TIME LEFT", "Time card has a clear small TIME LEFT header.")
	_expect(time_header != null and time_header.get_theme_font_size("font_size") == 8, "Time header uses the compact pixel-font size.")
	_expect(time_label != null, "Time card separates the large numeric countdown from its header.")
	_expect(time_label != null and time_label.get_theme_font_size("font_size") >= 14 and time_label.get_theme_font_size("font_size") <= 16, "Countdown is the focal 14–16 px pixel-font text.")
	_expect(time_panel != null and _count_descendants_of_type(time_panel, "ProgressBar") == 0, "Time card contains no progress/loading bar or percentage indicator.")
	_expect(quest_guide != null, "HUD provides the persistent Current Quest panel.")
	_expect(quest_heading != null and quest_heading.text == "CURRENT QUEST", "Active story shows the CURRENT QUEST heading.")
	_expect(quest_heading != null and quest_heading.get_theme_font_size("font_size") >= 8 and quest_heading.get_theme_font_size("font_size") <= 9, "Quest heading uses the compact pixel-font size.")
	_expect(quest_label != null and quest_label.autowrap_mode != TextServer.AUTOWRAP_OFF, "Quest objective wraps instead of overflowing.")
	_expect(quest_label != null and quest_label.get_theme_font_size("font_size") >= 9 and quest_label.get_theme_font_size("font_size") <= 11, "Quest objective remains readable at the requested pixel-font size.")
	_expect(hud.has_method("_set_quest_text"), "Quest updates use a single change-aware presentation path.")
	_expect(hud.has_method("_quest_layout_for_viewport"), "Quest layout is calculated responsively from viewport dimensions.")
	_expect(hud.get_node_or_null("TimeMargin/PlayerPanel") == null, "Overworld HUD does not retain the HP panel.")
	_expect(hud.get_node_or_null("TimeMargin/TimePanel/LivesRow") == null, "Overworld HUD does not render exploration lives.")
	_expect(_read_fixture("res://ui/battle_life_display.tscn").contains("PlayerLivesRow"), "Battle hearts remain in the separate battle UI.")

	if time_panel != null:
		var time_rect := time_panel.get_global_rect()
		_expect(time_rect.size.x >= 150.0 and time_rect.size.x <= 175.0, "Time panel stays within the requested compact 150–175 px width (got %.1f)." % time_rect.size.x)
		_expect(time_rect.size.y >= 48.0 and time_rect.size.y <= 58.0, "Time panel stays within the requested compact 48–58 px height (got %.1f)." % time_rect.size.y)
	if quest_guide != null:
		_expect(_rect_inside_viewport(quest_guide.get_global_rect()), "Quest guide remains inside the actual viewport.")
		_expect(quest_guide.size.y <= 100.0, "A short quest uses a compact content-fit panel height (got %.1f)." % quest_guide.size.y)
		_layout_observations["default"] = _describe_quest_layout(hud, quest_guide)


func _exercise_enemy_marker_gating(hud: CanvasLayer) -> void:
	var old_task_index: int = GameState.current_task_index
	var old_mode: Variant = GameState.get_mode()
	var old_battle_active: bool = GameState.battle_active
	var old_journey_complete: bool = GameState.journey_complete
	var old_oakleaf_defeats: Dictionary = GameState.oakleaf_defeated_bandits.duplicate(true)
	var old_deep_forest_defeats: Dictionary = GameState.deep_forest_defeated_bandits.duplicate(true)
	var old_pinehill_defeats: Dictionary = GameState.pinehill_defeated_bandits.duplicate(true)
	var old_pinehill_old_man: bool = GameState.pinehill_old_man_completed
	var old_wizard_defeated: bool = GameState.wizard_defeated
	var old_final_teacher_defeated: bool = GameState.final_teacher_defeated
	var old_return_stage: int = GameState.return_to_city_stage
	GameState.set_mode(GameState.GameMode.EXPLORATION)
	GameState.battle_active = false
	GameState.journey_complete = false
	GameState.oakleaf_defeated_bandits = {}
	GameState.deep_forest_defeated_bandits = {}
	GameState.pinehill_defeated_bandits = {}
	GameState.pinehill_old_man_completed = true
	GameState.wizard_defeated = false
	GameState.final_teacher_defeated = false
	GameState.return_to_city_stage = 2
	var names: Array[String] = ["Bandits", "Bandits2", "Bandits3", "Bandits4", "Bandits5", "Boss-Bandit", "Boss-Wizard", "Teacher", "FriendlyVillager"]
	var fixture := _make_map_actor_fixture(names)

	GameState.current_task_index = 2
	_expect(String(hud.call("_map_bandit_encounter_id", "pinehill", "Boss-Wizard")) == "pinehill_wizard", "Pinehill Wizard maps to its existing gated encounter ID.")
	_expect(String(hud.call("_map_bandit_encounter_id", "city_of_knowledge", "Teacher")) == "final_teacher", "The final Teacher maps to the existing gated challenge ID.")
	_expect(String(hud.call("_map_bandit_encounter_id", "oakleaf", "FriendlyVillager")) == "", "Friendly NPCs never receive combat encounter IDs.")
	_expect(_map_fixture_enemy_count(hud, fixture, "oakleaf") == 1, "Oakleaf HUD count and markers include only the currently quest-enabled bandit.")
	GameState.battle_active = true
	_expect(_map_fixture_enemy_count(hud, fixture, "oakleaf") == 0, "Combatants are not reported as available exploration encounters during battle.")
	GameState.battle_active = false

	GameState.current_task_index = GameState.DEEP_FOREST_BANDIT_TASK_INDEX
	_expect(_map_fixture_enemy_count(hud, fixture, "city_of_knowledge") == 5, "City bandit markers use the same task activation gate as gameplay.")
	_expect((hud.get("_map_npc_nodes") as Array).any(func(node: Node2D) -> bool: return String(node.name) == "Teacher"), "The Teacher remains an NPC marker before the final challenge activates.")
	_expect(not bool(hud.call("_is_map_encounter_active", "city_of_knowledge", "Teacher")), "The friendly City Teacher is excluded before the final challenge activates.")

	GameState.pinehill_defeated_bandits = {}
	GameState.current_task_index = GameState.PINEHILL_BANDIT_TASK_INDEX
	_expect(_map_fixture_enemy_count(hud, fixture, "pinehill") == 4, "Pinehill guard markers use the same activation gate as gameplay.")
	for encounter_id in GameState.PINEHILL_BANDIT_IDS:
		GameState.pinehill_defeated_bandits[encounter_id] = true
	GameState.current_task_index = GameState.WIZARD_TASK_INDEX
	_expect(_map_fixture_enemy_count(hud, fixture, "pinehill") == 1, "Only the activated Wizard is counted after Pinehill guards are defeated.")

	GameState.current_task_index = GameState.FINAL_TEACHER_TASK_INDEX
	var school_pack := load("res://interiors/school.tscn") as PackedScene
	var school_fixture := school_pack.instantiate() as Node2D if school_pack != null else null
	_expect(school_fixture != null and school_fixture.get_node_or_null("Teacher") is Node2D, "The actual School scene exposes its final Teacher encounter.")
	if school_fixture != null:
		school_fixture.free()
	var teacher_fixture := _make_map_actor_fixture(["Teacher"])
	_expect(_map_fixture_enemy_count(hud, teacher_fixture, "city_of_knowledge") == 1, "The final Teacher encounter is counted only while its challenge gate is active.")
	_expect((hud.call("_active_map_npc_positions", "city_of_knowledge") as Array).is_empty(), "The active final Teacher uses the encounter marker without a duplicate NPC marker.")
	_expect(int(hud.call("_interior_world_encounter_count", {"key": "city_of_knowledge", "scene": "res://scenes/city_of_knowledge.tscn"}, "city_of_knowledge")) == 1, "Interior enemy summary includes the active local Teacher encounter exactly once.")
	teacher_fixture.queue_free()

	GameState.current_task_index = old_task_index
	GameState.set_mode(old_mode)
	GameState.battle_active = old_battle_active
	GameState.journey_complete = old_journey_complete
	GameState.oakleaf_defeated_bandits = old_oakleaf_defeats
	GameState.deep_forest_defeated_bandits = old_deep_forest_defeats
	GameState.pinehill_defeated_bandits = old_pinehill_defeats
	GameState.pinehill_old_man_completed = old_pinehill_old_man
	GameState.wizard_defeated = old_wizard_defeated
	GameState.final_teacher_defeated = old_final_teacher_defeated
	GameState.return_to_city_stage = old_return_stage
	fixture.queue_free()
	hud.call("_collect_live_map_nodes", null)
	await get_tree().process_frame


func _make_map_actor_fixture(actor_names: Array[String]) -> Node2D:
	var fixture := Node2D.new()
	fixture.name = "MapEnemyGateFixture"
	get_tree().current_scene.add_child(fixture)
	for actor_name in actor_names:
		var actor := Node2D.new()
		actor.name = actor_name
		fixture.add_child(actor)
	return fixture


func _map_fixture_enemy_count(hud: CanvasLayer, fixture: Node2D, world_key: String) -> int:
	hud.call("_collect_live_map_nodes", fixture)
	var positions: Array = hud.call("_active_map_bandit_positions", world_key)
	return positions.size()


func _exercise_experience_hud(hud: CanvasLayer) -> void:
	var panel := hud.get_node_or_null("ExperienceStatusPanel") as PanelContainer
	var labels := hud.get_node_or_null("ExperienceStatusPanel/ExperienceStatusContent/ExperienceStatusLabels") as HBoxContainer
	var level_label := hud.get_node_or_null("ExperienceStatusPanel/ExperienceStatusContent/ExperienceStatusLabels/LevelLabel") as Label
	var value_label := hud.get_node_or_null("ExperienceStatusPanel/ExperienceStatusContent/ExperienceStatusLabels/ExperienceValueLabel") as Label
	var progress_bar := hud.get_node_or_null("ExperienceStatusPanel/ExperienceStatusContent/ExperienceProgressBar") as ProgressBar
	var gain_label := hud.get_node_or_null("ExperienceGainLabel") as Label
	_expect(panel != null and level_label != null and value_label != null and progress_bar != null, "HUD exposes a persistent Level/EXP progress card.")
	_expect(level_label != null and level_label.text.begins_with("LEVEL "), "XP card reports the current player level.")
	_expect(value_label != null and value_label.text.ends_with(" EXP"), "XP card reports current EXP and next-level requirement.")
	_expect(level_label != null and level_label.get_theme_font_size("font_size") == 8, "Player level uses readable 8 px pixel-font text.")
	_expect(value_label != null and value_label.get_theme_font_size("font_size") == 8, "EXP totals use readable 8 px pixel-font text.")
	_expect(panel != null and panel.size.x < 176.0, "Default Level/EXP card no longer reserves the former oversized width.")
	_expect(level_label != null and level_label.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and level_label.vertical_alignment == VERTICAL_ALIGNMENT_CENTER, "Level text is centered in both axes.")
	_expect(value_label != null and value_label.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and value_label.vertical_alignment == VERTICAL_ALIGNMENT_CENTER, "EXP text is centered in both axes.")
	var level_rect := level_label.get_global_rect() if level_label != null else Rect2()
	var value_rect := value_label.get_global_rect() if value_label != null else Rect2()
	var labels_rect := labels.get_global_rect() if labels != null else Rect2()
	_expect(labels != null and labels is HBoxContainer, "Level and EXP labels use one horizontal row.")
	_expect(level_label != null and value_label != null and absf(level_rect.get_center().y - value_rect.get_center().y) < 1.0 and level_rect.end.x + 1.0 <= value_rect.position.x, "LEVEL and EXP render side by side with a clear gap.")
	_expect(labels != null and absf(labels_rect.get_center().x - panel.get_global_rect().get_center().x) < 1.0, "The complete label row is centered inside the card.")
	_expect(value_label != null and value_label.autowrap_mode == TextServer.AUTOWRAP_OFF, "Long EXP values stay on a single line.")
	_expect(progress_bar != null and progress_bar.show_percentage == false, "EXP progress uses a bar without a distracting percentage label.")
	if panel == null:
		return
	var progress_rect := progress_bar.get_global_rect() if progress_bar != null else Rect2()
	_expect(progress_bar != null and is_equal_approx(progress_rect.get_center().x, panel.get_global_rect().get_center().x), "EXP bar is centered under both labels.")
	_expect(progress_bar != null and labels != null and progress_rect.position.y >= labels_rect.end.y and progress_rect.end.y <= panel.get_global_rect().end.y - 3.0, "EXP bar sits below the one-line labels with bottom padding.")
	var actual_viewport := get_viewport().get_visible_rect().size
	_expect(_rect_inside_viewport(panel.get_global_rect()), "EXP panel remains inside the live viewport.")
	var time_panel := hud.get_node_or_null("TimeMargin/TimePanel") as PanelContainer
	_expect(time_panel != null and not panel.get_global_rect().intersects(time_panel.get_global_rect()), "EXP panel does not overlap the time card.")
	_expect(gain_label != null and _rect_inside_viewport(gain_label.get_global_rect()), "EXP gain animation stays inside the live viewport.")

	var representative_sizes := [Vector2(1215.0, 844.0), Vector2(1215.0, 683.0), Vector2(1215.0, 607.0), Vector2(1215.0, 560.0), Vector2(1215.0, 546.0)]
	var objective := "Find the teacher, review the lesson, and defeat every remaining bandit before returning to the City of Knowledge."
	for viewport_size in representative_sizes:
		var safe := Rect2(Vector2.ZERO, viewport_size)
		var movement_rect := Rect2(Vector2(56.0, safe.end.y - 330.0), Vector2(230.0, 256.0))
		var xp_layout: Dictionary = hud.call("_experience_hud_layout_for_viewport", safe, movement_rect)
		var xp_rect: Rect2 = xp_layout["panel_rect"]
		var gain_rect: Rect2 = xp_layout["gain_rect"]
		var long_xp_layout: Dictionary = hud.call("_experience_hud_layout_for_viewport", safe, movement_rect, "LEVEL 123456", "999999999/500000000 EXP")
		var long_xp_rect: Rect2 = long_xp_layout["panel_rect"]
		var quest_layout: Dictionary = hud.call("_quest_layout_for_viewport", viewport_size, objective)
		var quest_rect := Rect2(quest_layout["position"], quest_layout["size"])
		_expect(safe.encloses(xp_rect) and safe.encloses(gain_rect), "Level/EXP bounds remain inside %s landscape viewport." % str(viewport_size))
		_expect(xp_rect.position.y >= movement_rect.end.y + 8.0 and not xp_rect.intersects(movement_rect), "Level/EXP panel sits below the movement pad without covering touch controls at %s." % str(viewport_size))
		_expect(not gain_rect.intersects(movement_rect), "EXP gain animation does not cover the movement pad at %s." % str(viewport_size))
		_expect(not xp_rect.intersects(quest_rect), "Level/EXP card does not overlap the quest panel at %s." % str(viewport_size))
		_expect(not gain_rect.intersects(quest_rect), "EXP gain animation does not overlap the quest panel at %s." % str(viewport_size))
		_expect(not xp_rect.intersects(Rect2(TIME_PANEL_RECT.position, TIME_PANEL_RECT.size)), "Level/EXP card remains below the timer at %s." % str(viewport_size))
		_expect(safe.encloses(long_xp_rect) and long_xp_rect.position.y >= movement_rect.end.y + 8.0, "Long level and EXP values expand within the safe viewport and remain below the D-pad at %s." % str(viewport_size))
		_expect(long_xp_rect.size.x >= float(long_xp_layout.get("labels_width", 0.0)) + 18.0 and float(long_xp_layout.get("font_size", 0)) >= 6.0, "Long LEVEL and EXP labels fit on one line with preserved readable minimum font at %s." % str(viewport_size))


func _exercise_time_display(hud: CanvasLayer) -> void:
	var time_label := hud.get_node_or_null(TIME_LABEL_PATH) as Label
	var time_panel := hud.get_node_or_null("TimeMargin/TimePanel") as PanelContainer
	_expect(hud.has_method("_format_remaining_time"), "HUD exposes a tested MM:SS formatter.")
	_expect(hud.has_method("_time_visual_state"), "HUD exposes deterministic time-warning threshold selection.")
	if hud.has_method("_format_remaining_time"):
		_expect(String(hud.call("_format_remaining_time", 3600.0)) == "60:00", "3600 seconds display as 60:00.")
		_expect(String(hud.call("_format_remaining_time", 754.0)) == "12:34", "754 seconds display as 12:34.")
		_expect(String(hud.call("_format_remaining_time", 59.0)) == "00:59", "59 seconds display as 00:59.")
		_expect(String(hud.call("_format_remaining_time", 0.0)) == "00:00", "0 seconds display as 00:00.")
	if hud.has_method("_time_visual_state"):
		_expect(String(hud.call("_time_visual_state", 60, 901.0)) == "NORMAL", "More than 15 minutes uses the normal time visual.")
		_expect(String(hud.call("_time_visual_state", 60, 900.0)) == "WARNING_15", "15 minutes enters the first warning state.")
		_expect(String(hud.call("_time_visual_state", 60, 300.0)) == "WARNING_5", "5 minutes enters the stronger warning state.")
		_expect(String(hud.call("_time_visual_state", 60, 60.0)) == "CRITICAL_1", "1 minute enters the critical visual state.")
		_expect(String(hud.call("_time_visual_state", 0, 60.0)) == "DISABLED", "A disabled time limit uses the neutral state.")

	GameState.playtime_limit_minutes = 60
	GameState.playtime_remaining_seconds = 300.0
	hud.call("_update_playtime_label")
	if time_label != null:
		_expect(time_label.text == "05:00", "Live time display shows exact remaining MM:SS, not rounded minutes.")
	var normal_color := Color.TRANSPARENT
	var timer_text_color := Color.TRANSPARENT
	if time_panel != null:
		var warning_style := time_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if warning_style != null:
			normal_color = warning_style.border_color
	if time_label != null:
		timer_text_color = time_label.get_theme_color("font_color")
	_expect(not normal_color.is_equal_approx(Color.TRANSPARENT), "Time threshold state is expressed with a visible frame color.")

	var normal_style_id := -1
	if time_panel != null:
		normal_style_id = time_panel.get_theme_stylebox("panel").get_instance_id()
	hud.call("_update_playtime_label")
	if time_panel != null:
		_expect(time_panel.get_theme_stylebox("panel").get_instance_id() == normal_style_id, "Unchanged timer frames reuse the existing panel style resource.")

	GameState.playtime_limit_minutes = 0
	hud.call("_update_playtime_label")
	if time_label != null:
		_expect(time_label.text == "--:--", "Disabled playtime limits display a clean --:-- value.")
	_expect(time_panel != null and _count_descendants_of_type(time_panel, "ProgressBar") == 0, "Disabled limits still leave no progress bar behind.")
	GameState.playtime_limit_minutes = 60
	GameState.playtime_remaining_seconds = 901.0
	hud.call("_update_playtime_label")
	var normal_frame := (time_panel.get_theme_stylebox("panel") as StyleBoxFlat).border_color if time_panel != null else Color.TRANSPARENT
	GameState.playtime_remaining_seconds = 300.0
	hud.call("_update_playtime_label")
	var warning_frame := (time_panel.get_theme_stylebox("panel") as StyleBoxFlat).border_color if time_panel != null else Color.TRANSPARENT
	GameState.playtime_remaining_seconds = 60.0
	hud.call("_update_playtime_label")
	var critical_frame := (time_panel.get_theme_stylebox("panel") as StyleBoxFlat).border_color if time_panel != null else Color.TRANSPARENT
	_expect(normal_frame != warning_frame and warning_frame != critical_frame, "15/5/1-minute thresholds only change the subtle time frame state.")
	if time_label != null:
		_expect(time_label.get_theme_color("font_color").is_equal_approx(timer_text_color), "Warning thresholds do not recolor or flash the timer text.")
	GameState.playtime_limit_minutes = 60
	GameState.playtime_remaining_seconds = 300.0
	hud.call("_update_playtime_label")


func _exercise_quest_display(hud: CanvasLayer) -> void:
	var quest_guide := hud.get_node_or_null(QUEST_GUIDE_PATH) as PanelContainer
	var quest_heading := hud.get_node_or_null(QUEST_HEADING_PATH) as Label
	var quest_label := hud.get_node_or_null(QUEST_LABEL_PATH) as Label
	if quest_guide == null or quest_heading == null or quest_label == null:
		return

	var original_index: int = GameState.current_task_index
	var original_quest := GameState.current_quest
	var original_journey_complete: bool = GameState.journey_complete
	GameState.journey_complete = false
	GameState.current_task_index = 1
	GameState.current_quest = GameState.get_current_quest_text()
	GameState.quest_changed.emit(GameState.current_quest)
	await get_tree().process_frame
	var first_quest := quest_label.text
	GameState.current_task_index = 2
	GameState.current_quest = GameState.get_current_quest_text()
	GameState.quest_changed.emit(GameState.current_quest)
	await get_tree().process_frame
	_expect(not first_quest.is_empty() and quest_label.text == GameState.current_quest.strip_edges() and quest_label.text != first_quest, "A real GameState quest change updates the displayed objective (first='%s', state='%s', display='%s', index=%d)." % [first_quest, GameState.current_quest, quest_label.text, GameState.current_task_index])

	var active_tween: Tween = hud.get("_quest_change_tween") as Tween
	var active_tween_id := active_tween.get_instance_id() if active_tween != null else -1
	GameState.quest_changed.emit(GameState.current_quest)
	GameState.quest_changed.emit(GameState.current_quest)
	var same_quest_tween: Tween = hud.get("_quest_change_tween") as Tween
	var same_quest_tween_id := same_quest_tween.get_instance_id() if same_quest_tween != null else -1
	_expect(active_tween != null and same_quest_tween_id == active_tween_id, "Repeated identical quest signals do not restart the change animation (first tween=%d, after repeats=%d)." % [active_tween_id, same_quest_tween_id])

	var long_objective := "Defeat the Five Bandits in the City of Knowledge, then continue to Pinehill Village and find someone who knows about the Wizard."
	_apply_quest_text(hud, long_objective)
	var narrow_layout: Dictionary = {}
	if hud.has_method("_quest_layout_for_viewport"):
		narrow_layout = hud.call("_quest_layout_for_viewport", Vector2(844.0, 509.0), long_objective)
	_expect(int(narrow_layout.get("line_count", 0)) >= 2, "Long objective is measured as wrapped lines at narrow game width.")
	_expect(quest_label.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART, "Long objective uses normal word wrapping.")
	_apply_quest_text(hud, "Defeat the Five Bandits in the City of Knowledge.")
	await get_tree().process_frame
	await get_tree().process_frame
	var actual_quest_size := quest_guide.size
	var actual_quest_minimum := quest_guide.get_combined_minimum_size()
	var actual_viewport := get_viewport().get_visible_rect().size
	_expect(
		actual_viewport.x >= 640.0 and actual_viewport.y >= 360.0
			and actual_quest_size.y <= 80.0
			and actual_quest_minimum.y <= 80.0
			and Rect2(Vector2.ZERO, actual_viewport).encloses(quest_guide.get_global_rect()),
		"The live City Bandit objective keeps QuestGuide compact and inside the actual rendered viewport (size=%s minimum=%s viewport=%s)." % [str(actual_quest_size), str(actual_quest_minimum), str(actual_viewport)]
	)
	_expect(
		absf(quest_guide.position.x - (actual_viewport.x - actual_quest_size.x) * 0.5) <= 1.0
			and quest_guide.position.y <= 16.0,
		"The compact quest indicator stays centered at the top of the live viewport."
	)

	GameState.journey_complete = true
	GameState.current_task_index = GameState.tasks.size()
	GameState.current_quest = "Math Champion"
	GameState.quest_changed.emit(GameState.current_quest)
	await get_tree().process_frame
	_expect(quest_guide.visible and quest_heading.text == "ACHIEVEMENT" and quest_label.text == "Math Champion", "Completed journey keeps the HUD visible with the Math Champion achievement.")

	GameState.journey_complete = original_journey_complete
	GameState.current_task_index = original_index
	GameState.current_quest = original_quest
	GameState.quest_changed.emit(GameState.current_quest)
	await get_tree().process_frame


func _exercise_responsive_layout(hud: CanvasLayer) -> void:
	GameState.set_mode(GameState.GameMode.EXPLORATION)
	var mobile_controls := MOBILE_CONTROLS_SCENE.instantiate() as CanvasLayer
	get_tree().current_scene.add_child(mobile_controls)
	if mobile_controls.has_method("configure"):
		mobile_controls.call("configure", true)
	var dialogue_overlay := DIALOGUE_OVERLAY_SCENE.instantiate() as CanvasLayer
	get_tree().current_scene.add_child(dialogue_overlay)
	await get_tree().process_frame
	var dialogue_panel := dialogue_overlay.get_node("DialoguePanel") as Control
	var dialogue_label := dialogue_overlay.get_node("DialoguePanel/DialogueLabel") as Label
	var actual_movement := mobile_controls.get_node("Root/MovementMargin") as Control
	var actual_action := mobile_controls.get_node("Root/ActionMargin") as Control
	dialogue_label.text = "The Elder says: The road to Pinehill begins through the City of Knowledge. Find the old guide, then return to the City of Knowledge."
	dialogue_panel.visible = false
	_expect(dialogue_overlay.layer > hud.layer, "Existing dialogue remains layered above the exploration HUD.")
	_expect(dialogue_label.autowrap_mode != TextServer.AUTOWRAP_OFF, "Dialogue text keeps its existing word-wrap behavior.")
	await get_tree().process_frame
	_expect(actual_movement.visible and actual_action.visible, "Movement and ACT controls are both visible during exploration QA.")
	var exploration_controls_snapshot := await _save_runtime_snapshot("user://qa_test_artifacts/game_hud_%s_controls_exploration.png" % _qa_run_id)
	_expect_runtime_snapshot(exploration_controls_snapshot, "exploration controls screenshot is saved under a new user-only QA path")
	var sizes: Array[Vector2] = [
		Vector2(844.0, 509.0),
		Vector2(900.0, 450.0),
		Vector2(1080.0, 486.0),
		Vector2(1170.0, 540.0),
		Vector2(1200.0, 540.0),
		Vector2(1215.0, 545.0),
		Vector2(1280.0, 720.0),
		Vector2(1024.0, 768.0),
		Vector2(1180.0, 820.0),
		Vector2(1200.0, 800.0),
		Vector2(1280.0, 800.0),
		Vector2(1440.0, 960.0),
		Vector2(1920.0, 1080.0),
	]
	for viewport_size in sizes:
		var layout: Dictionary = hud.call("_quest_layout_for_viewport", viewport_size, "Return to the City of Knowledge") if hud.has_method("_quest_layout_for_viewport") else {}
		var quest_rect := Rect2(Vector2(layout.get("position", Vector2.ZERO)), Vector2(layout.get("size", Vector2.ZERO)))
		var screen_rect := Rect2(Vector2.ZERO, viewport_size)
		var time_rect := Rect2(Vector2(14.0, 12.0), Vector2(164.0, 54.0))
		# These are the existing mobile-control margin anchors from mobile_controls.tscn,
		# evaluated against each target viewport without changing the scene or controls.
		var movement_rect := Rect2(Vector2(56.0, viewport_size.y - 330.0), Vector2(230.0, 256.0))
		var action_rect := Rect2(Vector2(viewport_size.x - 262.0, viewport_size.y - 262.0), Vector2(200.0, 160.0))
		var xp_layout: Dictionary = hud.call("_experience_hud_layout_for_viewport", screen_rect, movement_rect)
		var xp_rect: Rect2 = xp_layout["panel_rect"]
		var xp_gain_rect: Rect2 = xp_layout["gain_rect"]
		var minimap_diameter: float = RUNTIME_MAP_CANVAS.minimap_diameter_for_viewport(viewport_size)
		var minimap_rect := Rect2(Vector2(viewport_size.x - minimap_diameter - 88.0, 12.0), Vector2.ONE * minimap_diameter)
		var enemy_summary_rect: Rect2 = hud.call("_enemy_summary_layout_for_viewport", screen_rect, minimap_rect, action_rect)
		var long_enemy_summary_rect: Rect2 = hud.call("_enemy_summary_layout_for_viewport", screen_rect, minimap_rect, action_rect, "CITY OF KNOWLEDGE", "ENEMIES: 12345 LEFT")
		var settings_rect := Rect2(Vector2(viewport_size.x - 77.0, 12.0), Vector2(61.0, 60.0))
		_layout_observations["responsive_%dx%d" % [int(viewport_size.x), int(viewport_size.y)]] = {
			"quest": quest_rect,
			"time": time_rect,
			"movement_controls": movement_rect,
			"action_controls": action_rect,
		}
		_expect(screen_rect.encloses(quest_rect), "Quest panel fits within %dx%d viewport." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(not quest_rect.intersects(time_rect), "Quest and time panels do not overlap at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(is_equal_approx(quest_rect.position.y, 12.0), "Quest panel remains at the top HUD row at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(absf(minimap_rect.position.y - quest_rect.position.y) <= 1.0 and not quest_rect.intersects(minimap_rect), "Raised minimap begins level with Current Quest and sits beside it at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(quest_rect.size.x >= 340.0 and quest_rect.size.x <= 450.0, "Quest panel remains within its compact 340–450 px desktop width at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(not time_rect.intersects(movement_rect) and not time_rect.intersects(action_rect), "Top-left timer avoids the movement/ACT control areas at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(not quest_rect.intersects(movement_rect) and not quest_rect.intersects(action_rect), "Top-center quest avoids the movement/ACT control areas at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(screen_rect.encloses(xp_rect) and screen_rect.encloses(xp_gain_rect), "XP panel and toast remain inside the %dx%d viewport." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(xp_rect.position.y >= movement_rect.end.y + 8.0 and not xp_rect.intersects(movement_rect) and not xp_rect.intersects(action_rect), "XP panel stays below the D-pad and clear of ACT at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(not xp_gain_rect.intersects(movement_rect) and not xp_gain_rect.intersects(action_rect), "EXP toast stays clear of touch controls at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(screen_rect.encloses(minimap_rect) and not minimap_rect.intersects(settings_rect), "Minimap remains in bounds and clear of Settings at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(absf(enemy_summary_rect.get_center().x - (minimap_rect.get_center().x + 6.0)) <= 1.0, "World/enemy summary is shifted 6 px right of the minimap center at %dx%d when unobstructed." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(absf(enemy_summary_rect.position.y - minimap_rect.end.y - 10.0) <= 1.0, "World/enemy summary keeps a 10 px visible gap below the minimap at %dx%d when unobstructed." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(screen_rect.encloses(enemy_summary_rect) and not enemy_summary_rect.intersects(action_rect) and not enemy_summary_rect.intersects(minimap_rect), "World/enemy summary remains clear of the minimap and ACT controls at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(screen_rect.encloses(long_enemy_summary_rect) and not long_enemy_summary_rect.intersects(action_rect) and not long_enemy_summary_rect.intersects(minimap_rect), "Long world name and nonzero enemy count remain clear of the minimap and ACT at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
	# Mobile builds use stretch/aspect=expand: the logical width stays at the
	# project viewport width and the logical height expands to the device aspect.
	# Test those expanded logical canvases rather than raw physical resolutions.
	var dialogue_viewports: Array[Vector2] = [
		Vector2(1215.0, 683.0), # 16:9
		Vector2(1215.0, 608.0), # 18:9
		Vector2(1215.0, 561.0), # 19.5:9
		Vector2(1215.0, 546.0), # 20:9
		Vector2(1215.0, 844.0), # 1180x820 iPad landscape
		Vector2(1215.0, 545.0),
		Vector2(1280.0, 720.0),
		Vector2(1920.0, 1080.0),
	]
	for viewport_size in dialogue_viewports:
		var dialogue_rect := Rect2(
			Vector2(
				viewport_size.x * dialogue_panel.anchor_left + dialogue_panel.offset_left,
				viewport_size.y * dialogue_panel.anchor_top + dialogue_panel.offset_top
			),
			Vector2(
				viewport_size.x * (dialogue_panel.anchor_right - dialogue_panel.anchor_left) + dialogue_panel.offset_right - dialogue_panel.offset_left,
				viewport_size.y * (dialogue_panel.anchor_bottom - dialogue_panel.anchor_top) + dialogue_panel.offset_bottom - dialogue_panel.offset_top
			)
		)
		var action_rect := Rect2(Vector2(viewport_size.x - 262.0, viewport_size.y - 262.0), Vector2(200.0, 160.0))
		var dialogue_movement_rect := Rect2(Vector2(56.0, viewport_size.y - 330.0), Vector2(230.0, 256.0))
		var dialogue_experience_layout: Dictionary = hud.call("_experience_hud_layout_for_viewport", Rect2(Vector2.ZERO, viewport_size), dialogue_movement_rect)
		var dialogue_experience_rect: Rect2 = dialogue_experience_layout["panel_rect"]
		_layout_observations["dialogue_controls_%dx%d" % [int(viewport_size.x), int(viewport_size.y)]] = {
			"dialogue": dialogue_rect,
			"action": action_rect,
			"experience": dialogue_experience_rect,
		}
		_expect(Rect2(Vector2.ZERO, viewport_size).encloses(dialogue_rect), "Dialogue panel stays inside the %dx%d viewport." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(dialogue_rect.size.x >= 300.0, "Dialogue keeps at least 300 logical pixels of text width at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(not dialogue_rect.intersects(action_rect) and action_rect.position.x - dialogue_rect.end.x >= viewport_size.x * 0.04, "Dialogue and ACT keep separate hit regions and a clear visual gap at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
		_expect(not dialogue_rect.intersects(dialogue_experience_rect), "Dialogue stays clear of the Level/EXP HUD at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])

	var actual_viewport_size := get_viewport().get_visible_rect().size
	var actual_time := (hud.get_node("TimeMargin/TimePanel") as Control).get_global_rect()
	var actual_quest := (hud.get_node(QUEST_GUIDE_PATH) as Control).get_global_rect()
	_expect(not actual_time.intersects(actual_movement.get_global_rect()) and not actual_time.intersects(actual_action.get_global_rect()), "Time indicator avoids actual runtime movement/ACT controls at %dx%d." % [int(actual_viewport_size.x), int(actual_viewport_size.y)])
	_expect(not actual_quest.intersects(actual_movement.get_global_rect()) and not actual_quest.intersects(actual_action.get_global_rect()), "Quest indicator avoids actual runtime movement/ACT controls at %dx%d." % [int(actual_viewport_size.x), int(actual_viewport_size.y)])

	# Project physical handset sizes into the fixed landscape logical viewport.
	# Window.size does not resize this root Viewport, so reading Control.get_global_rect()
	# after changing the OS window would produce stale coordinates and false failures.
	var handset_sizes: Array[Vector2i] = [
		Vector2i(640, 360),
		Vector2i(844, 390),
		Vector2i(915, 412),
		Vector2i(1280, 720),
	]
	var logical_size := get_viewport().get_visible_rect().size
	var logical_movement := actual_movement.get_global_rect()
	var logical_action := actual_action.get_global_rect()
	for handset_size in handset_sizes:
		var scale := minf(float(handset_size.x) / logical_size.x, float(handset_size.y) / logical_size.y)
		var letterbox := (Vector2(handset_size) - logical_size * scale) * 0.5
		var handset_rect := Rect2(Vector2.ZERO, Vector2(handset_size))
		var movement_rect := Rect2(letterbox + logical_movement.position * scale, logical_movement.size * scale)
		var action_rect := Rect2(letterbox + logical_action.position * scale, logical_action.size * scale)
		_layout_observations["handset_%dx%d_landscape" % [handset_size.x, handset_size.y]] = {
			"fit_scale": scale,
			"letterbox": letterbox,
			"movement": movement_rect,
			"action": action_rect,
			"direction_touch_size_pixels": Vector2(70.0, 70.0) * scale,
			"action_touch_size_pixels": Vector2(112.0, 112.0) * scale,
		}
		_expect(handset_rect.encloses(movement_rect) and handset_rect.encloses(action_rect), "Projected controls stay inside the %dx%d landscape display." % [handset_size.x, handset_size.y])
		_expect(not movement_rect.intersects(action_rect), "Projected movement and ACT hitboxes stay separate at %dx%d landscape." % [handset_size.x, handset_size.y])

	GameState.set_mode(GameState.GameMode.DIALOGUE)
	dialogue_panel.visible = true
	await get_tree().process_frame
	await get_tree().process_frame
	var dialogue_rect := dialogue_panel.get_global_rect()
	var dialogue_action_rect := actual_action.get_global_rect()
	_layout_observations["dialogue_mobile_overlap"] = {
		"dialogue_panel": dialogue_rect,
		"act_action_margin": dialogue_action_rect,
		"intersection": dialogue_rect.intersection(dialogue_action_rect),
		"viewport": actual_viewport_size,
	}
	_expect(not actual_movement.visible, "Movement controls hide during dialogue.")
	_expect(actual_action.visible and _rect_inside_viewport(dialogue_action_rect), "ACT remains visible and within the configured runtime viewport during dialogue.")
	_expect(not dialogue_action_rect.intersects(dialogue_rect) and dialogue_action_rect.position.x - dialogue_rect.end.x >= actual_viewport_size.x * 0.04, "ACT hitbox and dialogue panel keep separate regions with a clear visual gap.")
	_expect(dialogue_panel.get_node_or_null("ContinuePrompt") == null, "Dialogue frame contains no extra ACT/TAP instruction; the live ACT control stays separate.")
	var dialogue_snapshot_error := await _save_runtime_snapshot("user://qa_test_artifacts/game_hud_%s_dialogue.png" % _qa_run_id)
	_expect_runtime_snapshot(dialogue_snapshot_error, "current-viewport dialogue/control screenshot is saved under a new user-only QA path")
	dialogue_panel.visible = false
	GameState.set_mode(GameState.GameMode.BATTLE)
	await get_tree().process_frame
	_expect(not mobile_controls.visible and not actual_action.visible, "Mobile controls are hidden during battle/quiz UI.")
	GameState.set_mode(GameState.GameMode.EXPLORATION)
	await get_tree().process_frame

	_apply_quest_text(hud, "Defeat the Five Bandits in the City of Knowledge, then continue to Pinehill Village and find someone who knows about the Wizard.")
	_apply_quest_text(hud, "Defeat the Five Bandits in the City of Knowledge, then continue to Pinehill Village and find someone who knows about the Wizard.")
	var quest_guide := hud.get_node_or_null(QUEST_GUIDE_PATH) as PanelContainer
	var quest_label := hud.get_node_or_null(QUEST_LABEL_PATH) as Label
	if quest_guide != null and quest_label != null:
		var narrow_layout: Dictionary = hud.call("_quest_layout_for_viewport", Vector2(844.0, 509.0), quest_label.text)
		quest_guide.position = narrow_layout.position
		quest_guide.size = narrow_layout.size
		await get_tree().process_frame
		_expect(Rect2(Vector2.ZERO, Vector2(844.0, 509.0)).encloses(quest_guide.get_global_rect()), "Long objective card fits the calculated 844x509 viewport layout.")
		_expect(quest_label.get_line_count() >= 2, "Long objective visibly wraps at its narrow responsive layout width.")
		_layout_observations["narrow"] = _describe_quest_layout(hud, quest_guide)
		_expect(dialogue_label.get_line_count() >= 2, "Long dialogue remains word-wrapped and readable at 844x509.")
		var narrow_snapshot_error := await _save_runtime_snapshot("user://qa_test_artifacts/game_hud_%s_narrow.png" % _qa_run_id)
		_expect_runtime_snapshot(narrow_snapshot_error, "narrow viewport HUD snapshot is saved in a new user-only QA artifact path")
	dialogue_overlay.queue_free()
	mobile_controls.queue_free()
	await get_tree().process_frame
	if hud.has_method("_layout_hud"):
		hud.call("_layout_hud")


func _exercise_notification_overlap(hud: CanvasLayer) -> void:
	var manager := get_tree().root.get_node_or_null("QuestNotificationManager")
	var quest_guide := hud.get_node_or_null(QUEST_GUIDE_PATH) as PanelContainer
	_expect(manager != null, "Quest notifications continue to use the existing shared manager.")
	if manager == null or quest_guide == null:
		return

	_apply_quest_text(hud, "Return to the City of Knowledge")
	if hud.has_method("_layout_hud"):
		hud.call("_layout_hud")
	GameState.set_mode(GameState.GameMode.EXPLORATION)
	manager.call("_on_progression_session_reset", "hud_runtime_test")
	manager.call("show_task_completed", "Task Complete", "Return to the Teacher", "hud-runtime-task-complete")
	var layout_frames := 0
	var completion_panel := manager.get("_task_complete_panel") as Control
	while (not bool(manager.get("_is_showing")) or (completion_panel != null and not completion_panel.visible)) and layout_frames < 20:
		await get_tree().process_frame
		layout_frames += 1
	await get_tree().process_frame
	var quest_rect := quest_guide.get_global_rect()
	if completion_panel != null:
		_expect(completion_panel.visible, "Task completion notification is presented by the shared manager.")
		var completion_rect := completion_panel.get_global_rect()
		_expect(completion_rect.position.y >= quest_rect.end.y - 1.0, "Task Complete stays below the persistent Current Quest panel.")
		_expect(not completion_rect.intersects(quest_rect), "Temporary completion notification does not cover the persistent Current Quest area.")
		_expect(quest_guide.visible and String(quest_guide.get_node("QuestContent/QuestLabel").text) == "Return to the City of Knowledge", "Current Quest remains intact behind the temporary notification.")
		var notification_layer := manager.get("_root_layer") as CanvasLayer
		_expect(notification_layer != null and notification_layer.layer > hud.layer, "Temporary notification renders above the persistent quest HUD.")
		await get_tree().create_timer(3.2).timeout
		_expect(not completion_panel.visible, "Temporary completion notification closes after its existing display duration.")
		_expect(quest_guide.visible and String(quest_guide.get_node("QuestContent/QuestLabel").text) == "Return to the City of Knowledge", "Current Quest remains visible after the temporary notification closes.")
	manager.call("_on_progression_session_reset", "hud_runtime_test_cleanup")


func _exercise_hud_singleton() -> void:
	var scene_hud_host := HUD_HOST_SCRIPT.new() as Node
	get_tree().current_scene.add_child(scene_hud_host)
	await get_tree().process_frame
	await get_tree().process_frame
	var hud_count := 0
	for child in get_tree().current_scene.get_children():
		if child.name == "GameHUD":
			hud_count += 1
	_expect(hud_count == 1, "SceneHudHost does not create a duplicate GameHUD instance.")
	scene_hud_host.queue_free()


func _rect_inside_viewport(rect: Rect2) -> bool:
	return Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).encloses(rect)


func _count_descendants_of_type(parent: Node, type_name: String) -> int:
	var count := 0
	for child in parent.get_children():
		if child.is_class(type_name):
			count += 1
		count += _count_descendants_of_type(child, type_name)
	return count


func _describe_quest_layout(hud: CanvasLayer, guide: Control) -> Dictionary:
	var content := guide.get_node_or_null("QuestContent") as Control
	var label := guide.get_node_or_null("QuestContent/QuestLabel") as Label
	var viewport_size := get_viewport().get_visible_rect().size
	var calculated_layout: Dictionary = hud.call("_quest_layout_for_viewport", viewport_size, label.text) if hud.has_method("_quest_layout_for_viewport") and label != null else {}
	return {
		"viewport": viewport_size,
		"guide_position": guide.position,
		"guide_size": guide.size,
		"guide_global_rect": guide.get_global_rect(),
		"guide_offsets": {"left": guide.offset_left, "top": guide.offset_top, "right": guide.offset_right, "bottom": guide.offset_bottom},
		"guide_anchors": {"left": guide.anchor_left, "top": guide.anchor_top, "right": guide.anchor_right, "bottom": guide.anchor_bottom},
		"guide_minimum": guide.get_combined_minimum_size(),
		"content_size": content.size if content != null else Vector2.ZERO,
		"content_minimum": content.get_combined_minimum_size() if content != null else Vector2.ZERO,
		"label_size": label.size if label != null else Vector2.ZERO,
		"label_minimum": label.get_combined_minimum_size() if label != null else Vector2.ZERO,
		"label_lines": label.get_line_count() if label != null else 0,
		"label_text": label.text if label != null else "<missing>",
		"calculated_layout": calculated_layout,
	}


func _save_runtime_snapshot(path: String) -> Error:
	if DisplayServer.get_name() == "headless":
		return ERR_UNAVAILABLE
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image == null:
		return ERR_UNAVAILABLE
	var absolute_path := ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(absolute_path.get_base_dir())
	return image.save_png(absolute_path)


func _expect_runtime_snapshot(result: Error, label: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("UI_CAPTURE_SKIPPED=headless label=%s" % label)
		return
	_expect(result == OK, label)


func _mobile_button_rects(mobile_controls: CanvasLayer) -> Dictionary:
	var rects := {}
	for button_name in ["UpButton", "LeftButton", "RightButton", "DownButton"]:
		var button := mobile_controls.find_child(button_name, true, false) as Control
		if button != null:
			rects[button_name] = button.get_global_rect()
	return rects


func _apply_quest_text(hud: CanvasLayer, text: String) -> void:
	if hud.has_method("_set_quest_text"):
		hud.call("_set_quest_text", text)
		return
	var guide := hud.get_node_or_null(QUEST_GUIDE_PATH) as Control
	var label := hud.get_node_or_null(QUEST_LABEL_PATH) as Label
	if guide != null:
		guide.visible = not text.is_empty()
	if label != null:
		label.text = text


func _read_fixture(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _expect(condition: bool, message: String) -> void:
	if condition:
		_passes += 1
	else:
		_failures.append(message)


func _finish() -> void:
	var result := {"passed": _passes, "failed": _failures.size(), "failures": _failures, "layout": _layout_observations}
	set_meta("game_hud_runtime_test_result", JSON.stringify(result))
	set_meta("game_hud_runtime_test_finished", true)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://qa_test_artifacts"))
	var result_file := FileAccess.open("user://qa_test_artifacts/game_hud_runtime_%s.json" % _qa_run_id, FileAccess.WRITE)
	if result_file != null:
		result_file.store_string(JSON.stringify(result))
		result_file.close()
	if _failures.is_empty():
		print("game_hud_runtime_test: PASS (%d/%d)" % [_passes, _passes])
	else:
		for failure in _failures:
			push_error(failure)
		print("game_hud_runtime_test: FAIL (%d/%d passed)" % [_passes, _passes + _failures.size()])
	if DisplayServer.get_name() == "headless":
		await get_tree().create_timer(0.2).timeout
		get_tree().quit(0 if _failures.is_empty() else 1)
