extends Node

const ROUTER := preload("res://scripts/progression_battle_encounter.gd")
const OLD_LADY := preload("res://scripts/progression_old_man_interaction.gd")
const RESULT_PATH := "user://qa/story_continuation_dialogue_test_result.json"
const PROFILE := {
	"player_name": "Story Continuation Fixture",
	"gender": "male",
	"grade_level": "Grade 1",
	"student_id": "87654321",
	"parent_id": "123456",
}

var _checks: Array[Dictionary] = []


func _ready() -> void:
	call_deferred("_run")


func _expect(condition: bool, label: String) -> void:
	_checks.append({"label": label, "passed": condition})
	if not condition:
		push_error(label)


func _run() -> void:
	# Preserve process-wide autoload lifetimes while the story fixture runs.
	# Tests use a blank API base and disabled sync instead of freeing nodes that
	# gameplay scenes still query during _ready.
	var http_api := get_node_or_null("/root/HttpApi")
	if http_api != null:
		http_api.set("base_url", "")
		http_api.set("local_qa_only", false)
		http_api.set("android_qa_mode", true)
		http_api.process_mode = Node.PROCESS_MODE_DISABLED
	var remote_sync := get_node_or_null("/root/RemoteSync")
	if remote_sync != null:
		remote_sync.process_mode = Node.PROCESS_MODE_DISABLED
	get_tree().node_added.connect(func(node: Node) -> void:
		if node is HTTPRequest:
			node.free()
			push_error("Story fixture rejected a live HTTPRequest node")
			get_tree().quit(2)
	)

	var state: Node = load("res://tools/preservation_regression_state.gd").new()
	state.fixture_path = "user://saves/story_continuation_%d.json" % Time.get_ticks_usec()
	add_child(state)
	state.start_new_game(PROFILE, false)
	_expect(String(state.tasks[state.CITY_NEXT_PATH_TASK_INDEX].quest_text) == "Go to the Pinehill Path.", "City School points to the Pinehill Path")
	_expect(String(state.tasks[state.DEEP_FOREST_BANDIT_TASK_INDEX].quest_text) == "Defeat the Five Bandits in the City of Knowledge.", "City Bandit objective is explicit")
	_expect(String(state.tasks[state.PINEHILL_ARRIVAL_TASK_INDEX].quest_text) == "Continue to Pinehill Village.", "City Bandit completion points to Pinehill")
	_expect(String(state.tasks[state.PINEHILL_OLD_MAN_TASK_INDEX].quest_text) == "Find someone who knows about the Wizard.", "Pinehill arrival points to the Old Lady")
	_expect(String(state.tasks[state.PINEHILL_BANDIT_TASK_INDEX].quest_text) == "Defeat the Wizard's 4 Guards.", "Old Lady completion points to four guards")
	_expect(String(state.tasks[state.WIZARD_TASK_INDEX].quest_text) == "Talk to the Wizard", "Four guards completion points to the Wizard interaction")
	_expect(String(state.tasks[state.RETURN_CITY_TASK_INDEX].quest_text) == "Return to the City of Knowledge.", "Wizard completion points back to City")
	_expect(String(state.tasks[state.FINAL_SCHOOL_TASK_INDEX].quest_text) == "Return to the School.", "City return points to School")
	_expect(String(state.tasks[state.FINAL_TEACHER_TASK_INDEX].quest_text) == "Face the Teacher's Final Challenge.", "School return points to final Teacher")

	_expect(OLD_LADY.DIALOGUE_LINES.size() == 4, "Old Lady uses the four-line conversation")
	_expect(OLD_LADY.WIZARD_THANKS_LINES == ["Old Lady: Thank you for defeating the Wizard.", "Old Lady: Good luck on the rest of your journey."], "Post-Wizard Old Lady thanks uses the two approved lines")
	_expect(OLD_LADY.WIZARD_THANKS_TRIGGER_RANGE > OLD_LADY.INTERACTION_RANGE and OLD_LADY.WIZARD_THANKS_STOP_DISTANCE <= OLD_LADY.INTERACTION_RANGE, "Post-Wizard event starts on approach and stops at normal conversation distance")
	_expect(OLD_LADY.INTERACTION_RANGE <= 24.0 and ROUTER.INTERACTION_RANGE <= 24.0, "Progression ACT interactions require a natural close conversation distance")
	_expect(String(FileAccess.get_file_as_string("res://scripts/progression_old_man_interaction.gd")).contains("body.move_and_slide()"), "Old Lady approaches by collision-aware movement instead of teleporting")
	_expect(ROUTER.WIZARD_INTRO_DIALOGUE.size() == 3, "Wizard intro uses the short three-line conversation")
	_expect(ROUTER.WIZARD_REVELATION_DIALOGUE.size() == 3, "Wizard revelation uses the focused three-line final-challenge conversation")
	_expect(ROUTER.WIZARD_REVELATION_DIALOGUE == ["Wizard: You have defeated me... but I am not the true Math Champion.", "Wizard: The real Math Champion is your Math Teacher.", "Wizard: If you want to become the greatest Math Champion, return to the School and face your final challenge."], "Wizard revelation directly identifies the Teacher as the final Math Champion challenge")
	_expect(String(state.WIZARD_COMPLETION_NOTIFICATION.get("title", "")) == "Pinehill Wizard Completed!", "Wizard victory has one explicit Pinehill completion notification")
	_expect(String(state.WIZARD_COMPLETION_NOTIFICATION.get("description", "")) == "Return to the City of Knowledge.", "Wizard completion notification points to the existing return objective")
	_expect(ROUTER.PINEHILL_GUARD_VICTORY_DIALOGUES.size() == 4, "Each Pinehill Guard has one short post-battle acknowledgement")
	for encounter_id in GameState.PINEHILL_BANDIT_IDS:
		_expect(not String(ROUTER.PINEHILL_GUARD_VICTORY_DIALOGUES.get(encounter_id, "")).strip_edges().is_empty(), "Pinehill Guard acknowledgement is authored for " + encounter_id)
	_expect(ROUTER.DEEP_FOREST_COMPLETE_DIALOGUE.size() == 1, "Deep Forest completion has a short notification")
	_expect(ROUTER.PINEHILL_GUARDS_COMPLETE_DIALOGUE.size() == 1, "Pinehill guard completion has a short notification")
	_expect(String(state.tasks[state.CITY_SCHOOL_TASK_INDEX].dialogue[0]) == "Teacher: You made it to the City of Knowledge.", "City Teacher opening line is canonical")
	_expect(String(state.tasks[state.FINAL_TEACHER_TASK_INDEX].dialogue[0]) == "Teacher: You finally discovered the truth.", "Final Teacher opening line is canonical")

	state.city_of_knowledge_unlocked = true
	state.city_school_stage_complete = true
	state.city_next_path_unlocked = true
	state.current_task_index = state.CITY_NEXT_PATH_TASK_INDEX
	state.handle_scene_entered("res://scenes/city_of_knowledge.tscn")
	_expect(state.current_task_index == state.DEEP_FOREST_BANDIT_TASK_INDEX, "City return activates the Deepest Forest objective after School completion")
	for encounter_id in state.DEEP_FOREST_BANDIT_IDS:
		state.record_progression_encounter_victory(encounter_id, false)
	_expect(state.pinehill_unlocked and state.current_task_index == state.PINEHILL_ARRIVAL_TASK_INDEX, "Five Deep Forest encounters unlock Pinehill")
	state.handle_scene_entered("res://scenes/pinehill_village.tscn")
	_expect(state.current_task_index == state.PINEHILL_OLD_MAN_TASK_INDEX, "Pinehill arrival opens the Old Lady stage")
	state.complete_pinehill_old_lady()
	_expect(state.current_task_index == state.PINEHILL_BANDIT_TASK_INDEX, "Old Lady gates the four guards")
	for encounter_id in state.PINEHILL_BANDIT_IDS:
		state.record_progression_encounter_victory(encounter_id, false)
	_expect(state.current_task_index == state.WIZARD_TASK_INDEX, "Four guards unlock the outdoor Wizard challenge")
	state.record_progression_encounter_victory("pinehill_wizard", false)
	_expect(state.current_task_index == state.RETURN_CITY_TASK_INDEX, "Wizard victory unlocks the City return")
	var quests_completed_before_thanks := int(state.total_quests_completed)
	state.call("complete_wizard_thanks_event")
	_expect(bool(state.get("wizard_thanks_complete")), "Post-Wizard Old Lady beat persists its one-time completion flag")
	_expect(int(state.total_quests_completed) == quests_completed_before_thanks, "Post-Wizard thank-you is story state, not a fabricated academic quest completion")
	var thanks_snapshot: Dictionary = state.call("build_save_data")
	state.set("wizard_thanks_complete", false)
	state.call("apply_save_data", thanks_snapshot, false)
	_expect(bool(state.get("wizard_thanks_complete")), "Post-Wizard one-time flag survives save/load and defaults compatibly")
	var legacy_snapshot: Dictionary = state.call("build_save_data")
	legacy_snapshot["scene_path"] = "res://scenes/pinehill_village.tscn"
	state.call("apply_save_data", legacy_snapshot, false)
	_expect(state.current_scene_path == "res://scenes/2nd Village/Pinehill Village.tscn" and not ResourceLoader.exists("res://scenes/pinehill_village.tscn"), "An old Pinehill save opens the canonical scene without the retired wrapper")
	state.handle_scene_entered("res://scenes/city_of_knowledge.tscn")
	_expect(state.current_task_index == state.FINAL_SCHOOL_TASK_INDEX, "City return opens the School stage")
	state.handle_scene_entered("res://interiors/school.tscn")
	_expect(state.current_task_index == state.FINAL_TEACHER_TASK_INDEX, "School opens the final Teacher stage")
	state.record_progression_encounter_victory("final_teacher", false)
	_expect(state.journey_complete and state.get_current_quest_text() == "Math Champion", "Final victory is monotonic and ends at Math Champion")
	await _verify_cutscene_dialogue_input()
	await _verify_interrupted_thanks_releases_control()
	await _verify_old_lady_road_approach()
	_verify_pinehill_lamp_depth()
	var notification_manager := get_node_or_null("/root/QuestNotificationManager")
	if notification_manager != null and notification_manager.has_method("_on_progression_session_reset"):
		notification_manager.call("_on_progression_session_reset", "story_dialogue_test_cleanup")
	await get_tree().create_timer(3.3).timeout
	await get_tree().process_frame

	var failed := _checks.filter(func(row: Dictionary) -> bool: return not bool(row.get("passed", false))).size()
	var evidence := {"passed": _checks.size() - failed, "failed": failed, "checks": _checks, "live_network_calls": 0}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://qa"))
	var result_file := FileAccess.open(RESULT_PATH, FileAccess.WRITE)
	if result_file != null:
		result_file.store_string(JSON.stringify(evidence, "\t"))
		result_file.close()
	print("STORY_CONTINUATION_DIALOGUE_TEST " + JSON.stringify({"passed": _checks.size() - failed, "failed": failed, "live_network_calls": 0}))
	if FileAccess.file_exists(state.fixture_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(state.fixture_path))
	state.queue_free()
	await get_tree().create_timer(0.2).timeout
	get_tree().quit(1 if failed else 0)


func _verify_cutscene_dialogue_input() -> void:
	var original_mode: int = GameState.get_mode()
	GameState.set_mode(GameState.GameMode.EXPLORATION)
	GameState.push_mode(GameState.GameMode.CUTSCENE)
	var controls := load("res://ui/mobile_controls.tscn").instantiate() as CanvasLayer
	add_child(controls)
	controls.call("configure", true)
	var overlay := load("res://ui/progression_dialogue_overlay.tscn").instantiate() as CanvasLayer
	add_child(overlay)
	var panel := overlay.get_node("DialoguePanel") as Control
	var label := overlay.get_node("DialoguePanel/DialogueLabel") as Label
	var speaker_label := overlay.get_node("DialoguePanel/DialogueNameplate/SpeakerNameLabel") as Label
	var viewport_size := panel.get_viewport_rect().size if panel != null else Vector2.ZERO
	var panel_size := panel.get_global_rect().size if panel != null else Vector2.ZERO
	var compact_panel := panel != null and panel_size.x <= viewport_size.x * 0.75 and absf(panel_size.y / viewport_size.y - 0.20) <= 0.02
	_expect(compact_panel, "Progression dialogue uses a compact readable panel instead of covering most gameplay")
	var closed := [0]
	overlay.dialogue_closed.connect(func() -> void: closed[0] += 1)
	Callable(overlay, "show_lines").call_deferred(OLD_LADY.WIZARD_THANKS_LINES, "Old Lady")
	await get_tree().process_frame
	_expect(not controls.get_node("Root/ActionMargin/ActionButton").is_visible_in_tree(), "CUTSCENE hides normal mobile ACT during the automatic Old Lady dialogue")
	_expect(speaker_label.visible and speaker_label.text == "Old Lady", "Automatic thank-you uses the Old Lady nameplate")
	_expect(label.text == "Thank you for defeating the Wizard....", "Automatic thank-you preserves its authored period and adds three continuation dots to the non-final page")
	_tap_dialogue_panel(panel)
	await get_tree().process_frame
	_expect(label.text == "Good luck on the rest of your journey." and closed[0] == 0, "One mobile panel tap advances exactly one thank-you message without ACT")
	_tap_dialogue_panel(panel)
	await get_tree().process_frame
	_expect(not panel.visible and closed[0] == 1, "A second mobile panel tap closes the automatic dialogue once")
	overlay.queue_free()
	await get_tree().process_frame
	var keyboard_overlay := load("res://ui/progression_dialogue_overlay.tscn").instantiate() as CanvasLayer
	add_child(keyboard_overlay)
	Callable(keyboard_overlay, "show_lines").call_deferred(OLD_LADY.WIZARD_THANKS_LINES, "Old Lady")
	await get_tree().process_frame
	Input.action_press("interact")
	await get_tree().process_frame
	_expect(keyboard_overlay.get_node("DialoguePanel/DialogueLabel").text == "Good luck on the rest of your journey.", "Keyboard interact advances the automatic dialogue without repeating the speaker prefix")
	Input.action_release("interact")
	await get_tree().process_frame
	Input.action_press("interact")
	await get_tree().process_frame
	_expect(not keyboard_overlay.get_node("DialoguePanel").visible, "Keyboard interact closes the automatic dialogue")
	Input.action_release("interact")
	keyboard_overlay.queue_free()
	await get_tree().process_frame
	var controller_overlay := load("res://ui/progression_dialogue_overlay.tscn").instantiate() as CanvasLayer
	add_child(controller_overlay)
	Callable(controller_overlay, "show_lines").call_deferred(OLD_LADY.WIZARD_THANKS_LINES, "Old Lady")
	await get_tree().process_frame
	Input.action_press("ui_accept")
	await get_tree().process_frame
	_expect(controller_overlay.get_node("DialoguePanel/DialogueLabel").text == "Good luck on the rest of your journey.", "Controller accept advances the automatic dialogue without repeating the speaker prefix")
	Input.action_release("ui_accept")
	await get_tree().process_frame
	Input.action_press("ui_accept")
	await get_tree().process_frame
	_expect(not controller_overlay.get_node("DialoguePanel").visible, "Controller accept closes the automatic dialogue")
	Input.action_release("ui_accept")
	controller_overlay.queue_free()
	controls.queue_free()
	await get_tree().process_frame
	GameState.set_mode(original_mode)


func _tap_dialogue_panel(panel: Control) -> void:
	var press := InputEventScreenTouch.new()
	press.pressed = true
	panel.gui_input.emit(press)
	var release := InputEventScreenTouch.new()
	release.pressed = false
	panel.gui_input.emit(release)


func _verify_interrupted_thanks_releases_control() -> void:
	var original_mode: int = GameState.get_mode()
	var original_thanks: bool = bool(GameState.wizard_thanks_complete)
	GameState.wizard_thanks_complete = false
	GameState.set_mode(GameState.GameMode.EXPLORATION)
	var actor := Node2D.new()
	actor.name = "InterruptedOldLady"
	add_child(actor)
	var component := OLD_LADY.new() as Node
	component.call("configure", actor)
	actor.add_child(component)
	component.set("_active", true)
	GameState.push_mode(GameState.GameMode.CUTSCENE)
	component.call_deferred("_show_wizard_thanks_dialogue")
	await get_tree().process_frame
	var overlay := get_node_or_null("ProgressionDialogueOverlay") as CanvasLayer
	_expect(overlay != null, "The post-Wizard event creates its progression dialogue overlay")
	if overlay != null:
		overlay.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
		_expect(GameState.get_mode() == GameState.GameMode.EXPLORATION, "Unexpected thank-you overlay closure releases CUTSCENE control")
		_expect(not bool(GameState.wizard_thanks_complete), "Interrupted thank-you does not mark its one-time story flag complete")
	actor.queue_free()
	await get_tree().process_frame
	GameState.wizard_thanks_complete = original_thanks
	GameState.set_mode(original_mode)


func _verify_old_lady_road_approach() -> void:
	var packed := load("res://scenes/2nd Village/Pinehill Village.tscn") as PackedScene
	var pinehill := packed.instantiate() as Node2D
	var first := pinehill.get_node_or_null("WizardThanksPath/Waypoint1") as Marker2D
	var meeting := pinehill.get_node_or_null("WizardThanksPath/MeetingPoint") as Marker2D
	var road := pinehill.get_node_or_null("Background/road") as TileMapLayer
	_expect(first != null and meeting != null, "Canonical Pinehill authors the Old Lady's road approach waypoints")
	if first != null and meeting != null and road != null:
		_expect(is_equal_approx(first.position.x, 336.0) and is_equal_approx(meeting.position.y, first.position.y), "Old Lady's route is vertical then horizontal, never diagonal")
		_expect(road.get_cell_source_id(road.local_to_map(first.position)) >= 0 and road.get_cell_source_id(road.local_to_map(meeting.position)) >= 0, "Old Lady's waypoints lie on authored Pinehill road tiles")
	pinehill.free()
	var original := {
		"mode": GameState.get_mode(),
		"wizard_defeated": GameState.wizard_defeated,
		"wizard_thanks_complete": GameState.wizard_thanks_complete,
		"return_to_city_stage": GameState.return_to_city_stage,
		"task": GameState.current_task_index,
		"playtime_authorized": GameState.playtime_authorized,
	}
	GameState.set_mode(GameState.GameMode.EXPLORATION)
	GameState.wizard_defeated = true
	GameState.wizard_thanks_complete = false
	GameState.return_to_city_stage = 2
	GameState.current_task_index = GameState.RETURN_CITY_TASK_INDEX
	GameState.playtime_authorized = true
	var world := Node2D.new()
	add_child(world)
	var path := Node2D.new()
	path.name = "WizardThanksPath"
	world.add_child(path)
	for entry in [{"name": "Waypoint1", "position": Vector2(336, 288)}, {"name": "MeetingPoint", "position": Vector2(384, 288)}]:
		var marker := Marker2D.new()
		marker.name = String(entry.name)
		marker.position = entry.position
		path.add_child(marker)
	var actor := (load("res://NPC/Npc/wandering_old_adult_women.tscn") as PackedScene).instantiate() as Node2D
	_expect(actor != null, "Post-Wizard fixture loads the authored Old Lady actor with walk animations")
	if actor == null:
		world.queue_free()
		return
	actor.position = Vector2(336, 253)
	actor.visible = false
	actor.set_physics_process(false)
	world.add_child(actor)
	var player := Node2D.new()
	player.position = Vector2(420, 320)
	player.add_to_group("player_character")
	world.add_child(player)
	var component := OLD_LADY.new() as Node
	component.call("configure", actor)
	actor.add_child(component)
	component.call("_begin_wizard_thanks_event", player)
	_expect(actor.visible, "Old Lady becomes visible before the post-Wizard approach starts")
	var route_is_cardinal := true
	var previous_route_point := actor.position
	for route_point in Array(component.get("_wizard_thanks_route")):
		var route_delta := Vector2(route_point) - previous_route_point
		route_is_cardinal = route_is_cardinal and (absf(route_delta.x) <= 0.01 or absf(route_delta.y) <= 0.01)
		previous_route_point = Vector2(route_point)
	var visited_authored_road_waypoint := false
	var played_walk_animation := false
	for _step in range(180):
		if not bool(component.get("_wizard_thanks_approaching")):
			break
		await get_tree().physics_frame
		visited_authored_road_waypoint = visited_authored_road_waypoint or actor.position.distance_to(Vector2(336, 288)) <= OLD_LADY.WIZARD_THANKS_ARRIVAL_EPSILON
		var visual := actor.get_node_or_null("Visual") as AnimatedSprite2D
		played_walk_animation = played_walk_animation or (visual != null and visual.is_playing() and String(visual.animation).begins_with("walk_"))
	_expect(route_is_cardinal, "Old Lady's authored approach route uses cardinal segments only")
	_expect(visited_authored_road_waypoint, "Old Lady begins the thank-you approach from the authored Pinehill road waypoint")
	_expect(played_walk_animation, "Old Lady plays an authored cardinal walk animation while approaching")
	_expect(actor.position.distance_to(player.position) <= OLD_LADY.WIZARD_THANKS_STOP_DISTANCE + 4.0, "Old Lady stops at a natural conversation distance from the frozen player")
	# The authored route starts the dialogue on the test scene root. Close that
	# fixture overlay before freeing the temporary world so its async dialogue
	# continuation can resume and release its function state normally.
	var pending_overlay := get_node_or_null("ProgressionDialogueOverlay") as CanvasLayer
	if pending_overlay != null:
		pending_overlay.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	world.queue_free()
	await get_tree().process_frame
	GameState.wizard_defeated = bool(original.wizard_defeated)
	GameState.wizard_thanks_complete = bool(original.wizard_thanks_complete)
	GameState.return_to_city_stage = int(original.return_to_city_stage)
	GameState.current_task_index = int(original.task)
	GameState.playtime_authorized = bool(original.playtime_authorized)
	GameState.set_mode(int(original.mode))


func _verify_pinehill_lamp_depth() -> void:
	var pinehill := (load("res://scenes/2nd Village/Pinehill Village.tscn") as PackedScene).instantiate() as Node2D
	_expect(pinehill.y_sort_enabled, "Pinehill world shares Y sorting between the player and lamps")
	var foreground_tree := pinehill.get_node_or_null("tree") as TileMapLayer
	var house := pinehill.get_node_or_null("House-Display") as Node2D
	_expect(foreground_tree != null and foreground_tree.y_sort_enabled and foreground_tree.z_index == 0, "Pinehill foreground trees use world Y sorting instead of a fixed depth above the player")
	_expect(house != null and house.y_sort_enabled and house.z_index == 0, "Pinehill houses share world Y sorting so the player is covered only when actually behind them")
	var authored_positions := [Vector2(216, 192), Vector2(160, 192), Vector2(344, 224), Vector2(216, 16), Vector2(216, 144), Vector2(312, 16), Vector2(312, 64), Vector2(344, 304), Vector2(344, 352), Vector2(264, 176), Vector2(264, 64), Vector2(392, 216), Vector2(391.99997, 352), Vector2(344, 432)]
	for index in range(57, 71):
		var lamp := pinehill.get_node_or_null("Sprite2D%d" % index) as Node2D
		_expect(lamp != null and lamp.z_index == 0 and lamp.position.is_equal_approx(authored_positions[index - 57]), "Pinehill lamp %d keeps its authored position and normal depth" % index)
		if lamp != null:
			var foot := lamp.get_node_or_null("CollisionShape2D") as CollisionShape2D
			_expect(foot != null and foot.shape != null and lamp.scale.is_equal_approx(Vector2(0.45, 0.38953486)), "Pinehill lamp %d keeps its original foot collision and scale" % index)
	pinehill.free()
