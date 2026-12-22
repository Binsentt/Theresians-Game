extends Node

const NEW_GAME := "res://scenes/new_game_scene.tscn"
const LOADING := "res://scenes/loading_screen.tscn"
const PLAYER_HOUSE := "res://interiors/player_house.tscn"
const HttpApiStub := preload("res://tools/test_profile_http_api_stub.gd")
const RemoteSyncStub := preload("res://tools/test_playtime_remote_sync_stub.gd")

var _checks := 0
var _failures: Array[String] = []
var _http: Node
var _remote: Node
var _state: Node
var _current_student_id := ""
var _terms_qa_acceptance_path := ""


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_promote_to_root()
	_http = get_node_or_null("/root/HttpApi")
	_remote = get_node_or_null("/root/RemoteSync")
	_state = get_node_or_null("/root/GameState")
	_expect(_http != null and _remote != null and _state != null, "canonical registration autoloads are available")
	if _http == null or _remote == null or _state == null:
		_finish()
		return
	var local_qa_guard := bool(_http.call("is_local_qa_mode")) \
		and bool(_remote.get("local_qa_only")) \
		and bool(_remote.call("_remote_writes_blocked"))
	_expect(local_qa_guard, "login contract uses local QA with all RemoteSync writes blocked")
	if not local_qa_guard:
		_finish()
		return
	var qa_artifact_dir := ProjectSettings.globalize_path("user://qa_test_artifacts")
	var qa_artifact_dir_ready := DirAccess.make_dir_recursive_absolute(qa_artifact_dir) == OK or DirAccess.dir_exists_absolute(qa_artifact_dir)
	_expect(qa_artifact_dir_ready, "login contract creates only its isolated QA artifact directory")
	if not qa_artifact_dir_ready:
		_finish()
		return
	_terms_qa_acceptance_path = "user://qa_test_artifacts/terms_startup_flow_test_new_game_login_%d.json" % Time.get_ticks_usec()
	var terms_path_selected := _state.has_method("set_terms_app_acceptance_path_for_qa") \
		and bool(_state.call("set_terms_app_acceptance_path_for_qa", _terms_qa_acceptance_path))
	_expect(terms_path_selected, "login contract selects an isolated QA-only Terms acceptance file")
	if not terms_path_selected:
		_finish()
		return
	var terms_acceptance_recorded := bool(_state.call("record_terms_app_acceptance"))
	_expect(terms_acceptance_recorded and bool(_state.call("has_current_terms_app_acceptance")), "login contract accepts Terms in its isolated QA profile")
	if not terms_acceptance_recorded:
		_finish()
		return
	_http.set_script(HttpApiStub)
	_remote.set_script(RemoteSyncStub)

	await _verify_current_eight_digit_pair_and_tutorial()
	await _verify_server_authorized_pair_is_not_blocked_by_a_stale_local_save()
	await _verify_six_digit_student_id_rejected()
	await _verify_wrong_parent()
	await _verify_missing_parent()
	await _verify_archived_parent()
	await _verify_deleted_family()
	await _verify_input_validation()
	_expect(await _wait_for_notifications_idle(8.0), "Quest notification timers finish before login contract shutdown")
	# A successful play request schedules a 0.75-second "Connecting..." UI
	# fallback. Let that production coroutine finish before this test quits, so
	# the harness does not abandon its SceneTreeTimer at process shutdown.
	var lifecycle_drain_timer := Timer.new()
	lifecycle_drain_timer.one_shot = true
	lifecycle_drain_timer.wait_time = 1.0
	add_child(lifecycle_drain_timer)
	lifecycle_drain_timer.start()
	await lifecycle_drain_timer.timeout
	lifecycle_drain_timer.queue_free()
	await get_tree().process_frame
	_finish()


func _verify_current_eight_digit_pair_and_tutorial() -> void:
	_current_student_id = _unused_student_id(8)
	_set_profile_response(200, _valid_profile_body("Current QA Student", "Grade 4"))
	var wizard := await _open_ids_step()
	if wizard == null:
		return
	_set_ids(wizard, _current_student_id, "654321")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	_expect(await _wait_for_visible(wizard.get_node("NameGradeSelect"), 240), "valid 8-digit Student plus linked Parent advances")
	_expect(_http.requests.size() == 1, "valid 8-digit submit emits exactly one request")
	_expect(_request_matches(_current_student_id, "654321"), "valid 8-digit submit uses the canonical GET route and Parent query")
	var name_input := wizard.get_node("NameGradeSelect/NameInput") as LineEdit
	var name_label := wizard.get_node("NameGradeSelect/NameLabel") as Label
	var grade_label := wizard.get_node("NameGradeSelect/GradeLabel") as Label
	var grade_display := wizard.get_node("NameGradeSelect/GradeValue") as LineEdit
	_expect(name_label.text == "STUDENT NAME" and name_input.text == "Current QA Student" and not name_input.editable, "verified Student name is displayed read-only under the STUDENT NAME label")
	_expect(grade_label.text == "GRADE LEVEL" and grade_display.text == "Grade 4" and not grade_display.editable, "verified Grade 4 is displayed read-only under the GRADE LEVEL label")
	_expect(String(wizard.get("selected_grade")) == "Grade 4", "canonical Grade is applied")
	await _wait_for_transition(wizard)
	var name_rect := name_input.get_global_rect()
	var grade_rect := grade_display.get_global_rect()
	var name_label_rect := name_label.get_global_rect()
	var grade_label_rect := grade_label.get_global_rect()
	var name_label_to_field := name_rect.position.y - name_label_rect.position.y
	var grade_label_to_field := grade_rect.position.y - grade_label_rect.position.y
	_expect(name_label_to_field > 0.0 and absf(name_label_to_field - grade_label_to_field) <= 1.0 and absf(name_label_rect.size.y - grade_label_rect.size.y) <= 1.0, "Grade label and field use the same visible spacing and label height as Student Name.")
	_expect(absf(name_rect.position.x - grade_rect.position.x) <= 1.0 and absf(name_rect.size.x - grade_rect.size.x) <= 1.0, "Student Name and Grade fields retain matching horizontal alignment and width.")
	_expect(absf(name_rect.size.y - grade_rect.size.y) <= 2.0 and name_input.editable == false and grade_display.editable == false, "Read-only fields retain matching compact heights.")
	await get_tree().process_frame
	var profile_screenshot_saved := await _capture_qa_screenshot("new_game_grade_field_spacing.png")
	if DisplayServer.get_name() == "headless":
		print("NEW_GAME_VISUAL_CAPTURE=SKIPPED reason=headless_renderer")
	else:
		_expect(profile_screenshot_saved, "Student Name and Grade spacing screenshot is saved under user-only QA artifacts.")
	var grade_buttons_hidden := true
	for grade_index in range(1, 7):
		var grade_button := wizard.get_node("NameGradeSelect/Grade%d" % grade_index) as BaseButton
		grade_buttons_hidden = grade_buttons_hidden and not grade_button.visible and grade_button.disabled
	_expect(grade_buttons_hidden, "all six manual Grade controls are hidden and disabled in New Game")
	_expect(not bool(wizard.get("_step_transitioning")), "the profile display transition completes before interaction")
	print("NEW GAME TRACE: student_length=8 parent_length=6 selected_grade=Grade 4 method=GET route=/api/game/profile/check/[STUDENT]?parent_id=[PARENT] sent=true status=200")

	var next_button := wizard.get_node("NameGradeSelect/Start") as BaseButton
	var next_label := next_button.get_node("Label") as Label
	_expect(next_label.text == "NEXT", "the verified student-information step labels its action NEXT")
	await _wait_for_transition(wizard)
	var next_click := await _click_label_center(next_button)
	_expect(String(next_click.get("hovered", "")).ends_with("/NameGradeSelect/Start"), "the visible NEXT label center resolves to the real button")
	_expect(int(next_click.get("pressed_count", 0)) == 1, "one NEXT tap emits exactly one signal")
	var carousel := wizard.get("_world_map_carousel") as Node
	_expect(carousel != null and bool(carousel.get_node("OverlayLayer").visible), "NEXT opens the World Map Preview after profile verification")
	_expect(get_tree().current_scene.scene_file_path == NEW_GAME, "NEXT does not start gameplay before a world is selected")
	if carousel == null:
		return
	var select_world := carousel.get_node("OverlayLayer/OverlayRoot/SelectWorldButton") as Button
	var world_status := carousel.get_node("OverlayLayer/OverlayRoot/WorldStatus") as Label
	_expect(select_world.visible and not select_world.disabled and select_world.text == "START", "eligible Oakleaf shows an enabled START action on the map")
	_expect(int(carousel.get("current_world_index")) == 0 and world_status.text == "AVAILABLE TO START", "New Game opens on the eligible Oakleaf world")
	next_button.pressed.emit()
	await get_tree().process_frame
	_expect(wizard.get("_world_map_carousel") == carousel and bool(carousel.get_node("OverlayLayer").visible), "repeated NEXT does not create a duplicate game or carousel")

	var right_arrow := carousel.get_node("OverlayLayer/OverlayRoot/RightArrow") as Button
	right_arrow.pressed.emit()
	await _wait_seconds(0.18)
	_expect(select_world.disabled and world_status.text == "LOCKED", "locked City remains unselectable in New Game")
	select_world.pressed.emit()
	await get_tree().process_frame
	_expect(get_tree().current_scene.scene_file_path == NEW_GAME and _remote.requests.is_empty(), "attempting START on a locked world does not enter gameplay or request a session")
	var left_arrow := carousel.get_node("OverlayLayer/OverlayRoot/LeftArrow") as Button
	left_arrow.pressed.emit()
	await _wait_seconds(0.18)
	_expect(not select_world.disabled and world_status.text == "AVAILABLE TO START", "returning to Oakleaf restores its eligible START action")

	select_world.pressed.emit()
	select_world.pressed.emit()
	_expect(await _wait_for_scene(LOADING, 240), "selecting eligible Oakleaf starts the canonical Loading flow")
	_expect(await _wait_for_scene(PLAYER_HOUSE, 480), "eligible Oakleaf starts the existing Player House tutorial entry")
	_expect(_state.is_tutorial_active(), "Tutorial is active after the valid New Game transition")
	var tutorial_npc := get_tree().current_scene.get_node_or_null("NPCTeacher")
	_expect(tutorial_npc != null and tutorial_npc.has_method("start_tutorial"), "the loaded Player House exposes its canonical tutorial teacher")
	if tutorial_npc != null and tutorial_npc.has_method("start_tutorial"):
		tutorial_npc.call("start_tutorial")
	await get_tree().process_frame
	await get_tree().process_frame
	var tutorial_panel := get_tree().current_scene.get_node_or_null("CanvasLayer/Panel") as Control
	_expect(tutorial_panel != null and tutorial_panel.visible, "the Player House tutorial dialogue is visible after the real New Game transition")
	if tutorial_panel != null:
		_expect(tutorial_panel.is_in_group("dialogue_ui"), "the shared HUD recognizes the Player House tutorial panel as dialogue")
		var tutorial_next := tutorial_panel.get_node_or_null("Button") as BaseButton
		_expect(tutorial_next != null and tutorial_next.visible and not tutorial_next.disabled, "the tutorial NEXT button is visible and enabled for progressing its dialogue")
		var tutorial_text_label := tutorial_panel.get_node_or_null("TextLabel") as Label
		_expect(tutorial_text_label != null and tutorial_text_label.text.begins_with("Welcome, student."), "the first tutorial page displays its welcome dialogue")
		print("TUTORIAL_CAPTURE_STATE step=%d panel_visible=%s next_visible=%s next_disabled=%s dialogue_characters=%d" % [int(tutorial_npc.get("step")), str(tutorial_panel.visible), str(tutorial_next != null and tutorial_next.visible), str(tutorial_next == null or tutorial_next.disabled), tutorial_text_label.text.length() if tutorial_text_label != null else 0])
		var game_hud := get_tree().root.find_child("GameHUD", true, false) as CanvasLayer
		var location_panel := game_hud.get("_location_panel") as Control if game_hud != null else null
		_expect(location_panel != null and not location_panel.visible, "Current Location is hidden during the active tutorial dialogue")
		var teacher_portrait := tutorial_panel.get_node_or_null("NPCImage") as TextureRect
		var experience_panel := game_hud.get("_experience_panel") as Control if game_hud != null else null
		if teacher_portrait != null and experience_panel != null:
			var portrait_rect := teacher_portrait.get_global_rect()
			var experience_rect := experience_panel.get_global_rect()
			_expect(is_equal_approx(teacher_portrait.scale.x, 26.053186) and is_equal_approx(teacher_portrait.scale.y, 3.8579047), "Teacher portrait retains its original approved scale")
			_expect(portrait_rect.position.x >= experience_rect.end.x + 12.0 and not portrait_rect.intersects(experience_rect), "Teacher portrait sits beside the Level/EXP panel without overlap")
		else:
			_expect(false, "Teacher portrait and Level/EXP panel are available for layout validation")
		var tutorial_screenshot_saved := await _capture_qa_screenshot("tutorial_teacher_dialogue.png")
		if DisplayServer.get_name() == "headless":
			print("TUTORIAL_VISUAL_CAPTURE=SKIPPED reason=headless_renderer")
		else:
			_expect(tutorial_screenshot_saved, "the actual New Game tutorial dialogue screenshot is saved under user-only QA artifacts")
		if tutorial_next != null:
			await _press(tutorial_next)
			_expect(int(tutorial_npc.get("step")) == 1 and (tutorial_panel.get_node("TextLabel") as Label).text == "Use T pad buttons to move.", "the tutorial NEXT button advances to the movement instruction")
			for expected_step in range(2, 8):
				_expect(tutorial_next.visible and not tutorial_next.disabled, "tutorial NEXT remains usable at dialogue step %d" % expected_step)
				await _press(tutorial_next)
				_expect(int(tutorial_npc.get("step")) == expected_step, "tutorial NEXT advances to dialogue step %d" % expected_step)
			await _press(tutorial_next)
			_expect(not tutorial_panel.visible and not _state.is_tutorial_active(), "the final tutorial NEXT dismisses dialogue and completes the tutorial activity")
			var mobile_controls := get_tree().current_scene.get_node_or_null("MobileControls") as CanvasLayer
			if mobile_controls != null and mobile_controls.has_method("configure"):
				mobile_controls.call("configure", true)
				await get_tree().process_frame
				var movement_controls := mobile_controls.get_node_or_null("Root/MovementMargin") as Control
				var action_margin := mobile_controls.get_node_or_null("Root/ActionMargin") as Control
				var action_button := mobile_controls.get_node_or_null("Root/ActionMargin/ActionButton") as BaseButton
				_expect(get_tree().root.get_node_or_null("InputManager") != null and not bool(get_tree().root.get_node("InputManager").call("is_input_locked")) and mobile_controls.visible and movement_controls != null and movement_controls.visible and action_button != null and action_button.visible and not action_button.disabled, "movement and interaction controls restore after tutorial dismissal")
				_expect(movement_controls != null and movement_controls.get_node_or_null("MovementPanel") == null and action_margin != null and action_margin.get_node_or_null("ActionPanel") == null, "owner-approved D-pad and ACT backgrounds remain removed")
				var controls_screenshot_saved := await _capture_qa_screenshot("tutorial_controls_restored.png")
				if DisplayServer.get_name() != "headless":
					_expect(controls_screenshot_saved, "the restored D-pad and ACT runtime screenshot is saved under user-only QA artifacts")
			else:
				_expect(false, "Player House includes the canonical mobile controls for tutorial restoration")
	_expect(String(_state.student_id) == _current_student_id and String(_state.parent_id) == "654321", "canonical linked identity is committed to GameState")
	_expect(_remote.requests.size() == 1, "duplicate world START activations create only one playtime request")

func _verify_server_authorized_pair_is_not_blocked_by_a_stale_local_save() -> void:
	_current_student_id = _unused_student_id(8)
	var fixture_path := _write_stale_local_save(_current_student_id)
	_expect(not fixture_path.is_empty(), "the stale local-save regression fixture is disposable and created locally")
	_expect(_state.has_existing_game_profile_for_student_id(_current_student_id), "the regression fixture reproduces the stale local-save guard")
	_set_profile_response(200, _valid_profile_body("Server Authorized Student", "Grade 5"))
	var wizard := await _open_ids_step()
	if wizard == null:
		_remove_local_fixture(fixture_path)
		return
	_set_ids(wizard, _current_student_id, "654321")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	_expect(await _wait_for_visible(wizard.get_node("NameGradeSelect"), 240), "the server-authorized profile reaches the verified profile step despite a stale local save")
	await _wait_for_transition(wizard)
	_expect(not _state.finalize_new_game_registration(), "the default GameState finalization guard still protects an existing device-local save")
	var playtime_count_before: int = _remote.requests.size()
	var next_button := wizard.get_node("NameGradeSelect/Start") as BaseButton
	_expect((next_button.get_node("Label") as Label).text == "NEXT", "stale-save flow uses NEXT before world selection")
	await _click_label_center(next_button)
	var carousel := wizard.get("_world_map_carousel") as Node
	_expect(carousel != null and bool(carousel.get_node("OverlayLayer").visible), "stale-save flow reaches World Map Preview only after server profile verification")
	if carousel == null:
		_remove_local_fixture(fixture_path)
		return
	var select_world := carousel.get_node("OverlayLayer/OverlayRoot/SelectWorldButton") as Button
	_expect(select_world.visible and not select_world.disabled and select_world.text == "START", "Oakleaf remains eligible for a server-authorized new game")
	select_world.pressed.emit()
	_expect(await _wait_for_scene(LOADING, 240), "server-authorized Oakleaf can replace the stale local save through the canonical Loading flow")
	_remove_local_fixture(fixture_path)
	_expect(await _wait_for_scene(PLAYER_HOUSE, 480), "the server-authorized profile reaches the Player House tutorial")
	_expect(String(_state.student_id) == _current_student_id, "the server-authorized profile remains the active identity after stale-save replacement")
	_expect(_remote.requests.size() == playtime_count_before + 1, "stale-save replacement adds exactly one playtime request")
func _verify_six_digit_student_id_rejected() -> void:
	_current_student_id = _unused_student_id(6)
	var wizard := await _open_ids_step()
	if wizard == null:
		return
	var requests_before: int = _http.requests.size()
	_set_ids(wizard, _current_student_id, "654321")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	await _wait_for_transition(wizard)
	_expect(wizard.get_node("StudentParentId").visible and not wizard.get_node("NameGradeSelect").visible, "six-digit Student ID remains invalid under the current eight-digit ID contract")
	_expect(_validation_text(wizard) == "Student ID must contain exactly 8 digits.", "six-digit Student ID shows the current validation message")
	_expect(_http.requests.size() == requests_before, "invalid six-digit Student ID is rejected before the profile endpoint")


func _verify_wrong_parent() -> void:
	_set_profile_response(403, {
		"ok": false,
		"can_play": false,
		"should_block": true,
		"error": "This Student is not linked to this Parent account.",
	})
	var wizard := await _open_ids_step()
	if wizard == null:
		return
	_set_ids(wizard, _unused_student_id(8), "654321")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	await _wait_for_transition(wizard)
	_expect(wizard.get_node("StudentParentId").visible and not wizard.get_node("NameGradeSelect").visible, "wrong Parent stays on the ID step")
	_expect(_validation_text(wizard) == "This Student is not linked to this Parent account.", "wrong Parent renders the truthful HTTP 403 error")


func _verify_missing_parent() -> void:
	_set_profile_response(404, {"ok": false, "error": "Parent ID does not exist."})
	var wizard := await _open_ids_step()
	if wizard == null:
		return
	_set_ids(wizard, _unused_student_id(8), "654321")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	await _wait_for_transition(wizard)
	_expect(wizard.get_node("StudentParentId").visible and not wizard.get_node("NameGradeSelect").visible, "missing Parent stays on the ID step")
	_expect(_validation_text(wizard) == "Parent ID does not exist.", "missing Parent renders the truthful HTTP 404 error")


func _verify_archived_parent() -> void:
	_set_profile_response(403, {
		"ok": false,
		"can_play": false,
		"should_block": true,
		"error": "Parent account is archived.",
	})
	var wizard := await _open_ids_step()
	if wizard == null:
		return
	_set_ids(wizard, _unused_student_id(8), "654321")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	await _wait_for_transition(wizard)
	_expect(wizard.get_node("StudentParentId").visible and not wizard.get_node("NameGradeSelect").visible, "archived Parent stays on the ID step")
	_expect(_validation_text(wizard) == "Parent account is archived.", "archived Parent rejection remains truthful")


func _verify_deleted_family() -> void:
	_set_profile_response(404, {
		"ok": false,
		"can_play": false,
		"error": "Student or Parent account does not exist.",
	})
	var wizard := await _open_ids_step()
	if wizard == null:
		return
	_set_ids(wizard, _unused_student_id(8), "654321")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	await _wait_for_transition(wizard)
	_expect(wizard.get_node("StudentParentId").visible and not wizard.get_node("NameGradeSelect").visible, "deleted family stays on the ID step")
	_expect(_validation_text(wizard) == "Student or Parent account does not exist.", "deleted relationship rejection remains truthful")


func _verify_input_validation() -> void:
	_set_profile_response(200, _valid_profile_body("Unused", "Grade 1"))
	var wizard := await _open_ids_step()
	if wizard == null:
		return
	_set_ids(wizard, "1234567", "654321")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	_expect(_http.requests.is_empty(), "invalid Student length is rejected before any request")
	_expect(_validation_text(wizard).begins_with("Student ID"), "invalid Student length renders a visible validation error")

	_set_ids(wizard, _unused_student_id(8), "12345")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	_expect(_http.requests.is_empty(), "invalid Parent length is rejected before any request")
	_expect(_validation_text(wizard).begins_with("Parent ID"), "invalid Parent length renders a visible validation error")


func _open_ids_step() -> Node:
	_state.clear_new_game_registration()
	_http.requests.clear()
	var previous_scene := get_tree().current_scene
	var result := get_tree().change_scene_to_file(NEW_GAME)
	_expect(result == OK, "New Game scene opens")
	if result != OK or not await _wait_for_replaced_scene(NEW_GAME, previous_scene, 240):
		return null
	var wizard := get_tree().current_scene.get_node_or_null("TextureRect2")
	_expect(wizard != null, "New Game registration controller is present")
	if wizard == null:
		return null
	await _press(wizard.get_node("GenderSelect/MaleBtn") as BaseButton)
	await _press(wizard.get_node("GenderSelect/GenderContinue") as BaseButton)
	_expect(await _wait_for_visible(wizard.get_node("StudentParentId"), 180), "Gender step advances to Student/Parent IDs")
	await _wait_for_transition(wizard)
	return wizard


func _set_profile_response(status: int, body: Dictionary) -> void:
	_http.profile_result = {"ok": status >= 200 and status < 300, "status": status, "body": body}


func _valid_profile_body(student_name: String, grade: String) -> Dictionary:
	return {
		"ok": true,
		"can_play": true,
		"should_block": false,
		"canonical_profile": {"name": student_name, "grade_level": grade, "section": "Amethyst"},
		"learning_cycle": {},
	}


func _set_ids(wizard: Node, student_code: String, parent_code: String) -> void:
	_set_text(wizard.get_node("StudentParentId/StudentIdInput") as LineEdit, student_code)
	_set_text(wizard.get_node("StudentParentId/ParentIdInput") as LineEdit, parent_code)


func _set_text(field: LineEdit, value: String) -> void:
	field.text = value
	field.text_changed.emit(value)


func _request_matches(student_code: String, parent_code: String) -> bool:
	if _http.requests.size() != 1:
		return false
	var request: Dictionary = _http.requests[0]
	return request.get("kind") == "get" \
		and request.get("path") == "/api/game/profile/check/" + student_code \
		and request.get("payload", {}) == {"parent_id": parent_code}


func _unused_student_id(length: int) -> String:
	var maximum := 100000000 if length == 8 else 1000000
	var value := int(Time.get_ticks_usec() % maximum)
	for offset in 100:
		var candidate := str((value + offset) % maximum).pad_zeros(length)
		if not _state.has_existing_game_profile_for_student_id(candidate):
			return candidate
	return ("8" if length == 8 else "6").repeat(length)


func _write_stale_local_save(student_code: String) -> String:
	var directory_path := ProjectSettings.globalize_path("user://saves")
	if DirAccess.make_dir_recursive_absolute(directory_path) != OK:
		return ""
	var path := "user://saves/start_play_stale_%d.json" % Time.get_ticks_usec()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(JSON.stringify({"student_id": student_code}))
	file.close()
	return path


func _remove_local_fixture(path: String) -> void:
	if not path.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _capture_qa_screenshot(file_name: String) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	await RenderingServer.frame_post_draw
	var viewport_texture := get_viewport().get_texture()
	if viewport_texture == null:
		return false
	var image := viewport_texture.get_image()
	if image == null or image.is_empty():
		return false
	var screenshot_dir := ProjectSettings.globalize_path("user://qa_test_artifacts")
	if DirAccess.make_dir_recursive_absolute(screenshot_dir) != OK and not DirAccess.dir_exists_absolute(screenshot_dir):
		return false
	return image.save_png(screenshot_dir.path_join(file_name)) == OK


func _validation_text(wizard: Node) -> String:
	var label := wizard.get_node("ValidationPanel/MarginContainer/ValidationLabel") as Label
	return label.text


func _press(button: BaseButton) -> void:
	button.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame


func _click_label_center(button: BaseButton) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		await get_tree().process_frame
	else:
		await RenderingServer.frame_post_draw
	var label := button.get_node("Label") as Control
	var position := label.get_global_transform_with_canvas() * (label.size / 2.0)
	var record := {
		"hovered": "none",
		"pressed_count": 0,
	}
	button.pressed.connect(func() -> void: record.pressed_count += 1, CONNECT_ONE_SHOT)
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	get_viewport().push_input(motion, true)
	await get_tree().process_frame
	var hovered := get_viewport().gui_get_hovered_control()
	record.hovered = str(hovered.get_path()) if hovered != null else "none"
	for is_pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = position
		event.global_position = position
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if is_pressed else 0
		event.pressed = is_pressed
		get_viewport().push_input(event, true)
	await get_tree().process_frame
	await get_tree().process_frame
	return record


func _wait_for_transition(wizard: Node) -> void:
	for _index in 240:
		if not bool(wizard.get("_step_transitioning")):
			return
		await get_tree().process_frame


func _wait_for_visible(node: CanvasItem, frames: int) -> bool:
	for _index in frames:
		if node.visible:
			return true
		await get_tree().process_frame
	return false


func _wait_for_scene(path: String, max_frames: int) -> bool:
	# Threaded scene imports can complete after hundreds of headless frames when
	# those frames run faster than wall time. Check every frame so brief loading
	# scenes are observed, and periodically yield real time for the loader thread.
	var poll_timer := Timer.new()
	poll_timer.one_shot = true
	poll_timer.wait_time = 0.2
	add_child(poll_timer)
	var reached := false
	for frame_index in max_frames:
		if get_tree().current_scene != null and get_tree().current_scene.scene_file_path == path:
			reached = true
			break
		await get_tree().process_frame
		if frame_index % 6 == 5:
			poll_timer.start()
			await poll_timer.timeout
			poll_timer.stop()
	if not reached and get_tree().current_scene != null:
		reached = get_tree().current_scene.scene_file_path == path
	poll_timer.queue_free()
	await get_tree().process_frame
	return reached


func _wait_seconds(seconds: float) -> void:
	var wait_timer := Timer.new()
	wait_timer.one_shot = true
	wait_timer.wait_time = seconds
	add_child(wait_timer)
	wait_timer.start()
	await wait_timer.timeout
	wait_timer.queue_free()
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


func _wait_for_replaced_scene(path: String, previous_scene: Node, frames: int) -> bool:
	for _index in frames:
		if get_tree().current_scene != null and get_tree().current_scene != previous_scene \
				and get_tree().current_scene.scene_file_path == path:
			return true
		await get_tree().process_frame
	return false


func _promote_to_root() -> void:
	var tree := get_tree()
	var harness := get_parent()
	if tree != null and harness != null:
		# Keep this test controller alive while its individual flows replace the
		# Main Menu and New Game scenes below it.
		if tree.current_scene == self:
			tree.current_scene = null
		harness.remove_child(self)
		tree.root.add_child(self)


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func _finish() -> void:
	var music_manager := get_node_or_null("/root/MusicManager")
	if music_manager != null and music_manager.has_method("stop_music"):
		# The manager watches current_scene and can start another track on the
		# same frame the test is closing. Disable that watcher for test teardown.
		music_manager.set_process(false)
		await music_manager.stop_music()
	var music_player := get_node_or_null("/root/MusicManager/BackgroundMusicPlayer") as AudioStreamPlayer
	if music_player != null:
		var fade_tween := music_manager.get("_fade_tween") as Tween
		if fade_tween != null and fade_tween.is_running():
			fade_tween.kill()
		music_player.stop()
		music_player.stream = null
		music_player.volume_db = 0.0
		await get_tree().process_frame
		await get_tree().process_frame
	_expect(music_player == null or (not music_player.playing and music_player.stream == null),
		"Music playback resources are released before login contract shutdown")
	if _state != null and _state.has_method("reset_terms_app_acceptance_path_for_qa"):
		_state.call("reset_terms_app_acceptance_path_for_qa")
	if not _terms_qa_acceptance_path.is_empty() and FileAccess.file_exists(_terms_qa_acceptance_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_terms_qa_acceptance_path))
	var file := FileAccess.open("res://tools/new_game_login_contract_test_result.json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({
			"passed": _checks - _failures.size(),
			"failed": _failures.size(),
			"failures": _failures,
		}, "\t"))
		file.close()
	if _failures.is_empty():
		print("NEW_GAME_LOGIN_CONTRACT_TEST PASS checks=%d failures=0" % _checks)
		get_tree().quit(0)
		return
	for failure in _failures:
		push_error(failure)
	print("NEW_GAME_LOGIN_CONTRACT_TEST FAIL checks=%d failures=%d" % [_checks, _failures.size()])
	get_tree().quit(1)
