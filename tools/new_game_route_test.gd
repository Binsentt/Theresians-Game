extends SceneTree

const MAIN_MENU := "res://scenes/main_menu.tscn"
const NEW_GAME := "res://scenes/new_game_scene.tscn"
const LOADING := "res://scenes/loading_screen.tscn"
const PLAYER_HOUSE := "res://interiors/player_house.tscn"
const LeaseHttpApi := preload("res://tools/test_http_api_new_game_lease_stub.gd")

var failures: Array[String] = []

func _initialize() -> void:
	var root := get_root()
	if root != null:
		var http_api := root.get_node_or_null("HttpApi")
		if http_api != null:
			http_api.set_script(LeaseHttpApi)
	call_deferred("_run")

func _run() -> void:
	if not await _load_scene(MAIN_MENU):
		_report_failure_and_quit("MAIN_MENU")
		return
	print("MAIN_MENU: PASS")

	var menu_btn := current_scene.get_node("VBoxContainer/NewGameBtn") as Button
	if menu_btn == null:
		failures.append("MainMenu NewGameBtn missing from actual tree")
		_report_failure_and_quit("NEW_GAME_NAVIGATION")
		return

	await _press(menu_btn)
	if not await wait_for_scene(NEW_GAME, 180):
		failures.append("Navigation did not reach new_game_scene.tscn")
		_report_failure_and_quit("NEW_GAME_NAVIGATION")
		return
	print("NEW_GAME_NAVIGATION: PASS")

	var wizard := current_scene.get_node("TextureRect2")
	_assert(wizard != null, "TextureRect2 exists in actual new_game scene")
	_assert(wizard.get_node("GenderSelect").visible, "New Game opens on Gender")
	_assert(not wizard.get_node("StudentParentId").visible, "Gender step hides IDs until Continue")
	_assert(not wizard.get_node("NameGradeSelect").visible, "Gender step hides Name/Grade until IDs")
	print("GENDER_SELECTION: PASS")

	await _press(wizard.get_node("GenderSelect/MaleBtn") as BaseButton)
	await _press(wizard.get_node("GenderSelect/GenderContinue") as BaseButton)
	await _wait_seconds(0.25)
	_assert(not wizard.get_node("GenderSelect").visible, "Gender panel hides after continue")
	_assert(wizard.get_node("StudentParentId").visible, "IDs panel is visible after continue")
	print("GENDER_SELECTION_MALE: PASS")
	print("GENDER_TO_IDS: PASS")

	var student_input: LineEdit = wizard.get_node("StudentParentId/StudentIdInput")
	var parent_input: LineEdit = wizard.get_node("StudentParentId/ParentIdInput")
	var student_label: Label = wizard.get_node("StudentParentId/StudentIdLabel")
	_assert(student_label.text == "STUDENT ID (8 DIGITS)", "New Game visibly presents the current Student ID format as eight digits")
	_assert(student_label.get_minimum_size().x <= student_label.size.x, "Eight-digit Student ID label fits without resizing the New Game layout")
	_assert(student_input.max_length == 8, "Student ID field accepts up to eight digits")
	_assert(parent_input.max_length != 8, "Parent ID remains separate from the Student eight-digit limit")
	_assert(student_input.position == Vector2(336, 184) and student_input.size == Vector2(573, 78), "Student ID input retains its existing layout")

	student_input.clear()
	student_input.grab_focus()
	student_input.insert_text_at_caret("12345678")
	await process_frame
	_assert(student_input.text == "12345678", "Student ID field accepts all eight typed digits")
	student_input.insert_text_at_caret("9")
	await process_frame
	_assert(student_input.text == "12345678", "Student ID field rejects a ninth typed digit")
	student_input.clear()
	await _type_characters(student_input, "12A34B5678")
	_assert(student_input.text == "12345678", "Student ID field sanitizes non-digit typing without reducing eight-digit capacity")
	parent_input.clear()
	await _type_characters(parent_input, "6543210")
	_assert(parent_input.text == "654321", "Parent ID field rejects a seventh typed digit")
	_set_line_edit_text(student_input, "00123456")
	_set_line_edit_text(parent_input, "654321")
	await _wait_seconds(0.25)
	_assert(student_input.text == "00123456", "Eight-digit Student ID preserves leading zeros")
	_assert(parent_input.text == "654321", "Parent ID accepts valid placeholder")
	print("STUDENT_ID_INPUT: PASS")
	print("LEADING_ZERO: PASS")
	print("PARENT_ID_INPUT: PASS")

	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	await _wait_seconds(0.5)
	_assert(wizard.get_node("NameGradeSelect").visible, "validated canonical profile reveals the read-only student information step")
	var name_input: LineEdit = wizard.get_node("NameGradeSelect/NameInput")
	var grade_display: LineEdit = wizard.get_node("NameGradeSelect/GradeValue")
	_assert(name_input.text == "Ava Santos", "canonical Student name fills the read-only display")
	_assert(not name_input.editable and name_input.focus_mode == Control.FOCUS_NONE, "canonical Student name remains read-only")
	_assert(grade_display.text == "Grade 3" and not grade_display.editable, "canonical Grade fills its read-only display")
	_assert(wizard.get_node("NameGradeSelect/NameLabel").text == "STUDENT NAME", "student information label uses approved wording")
	_assert(wizard.get_node("NameGradeSelect/GradeLabel").text == "GRADE LEVEL", "grade information label uses approved wording")
	_assert(wizard.get_node("NameGradeSelect/Start/Label").text == "NEXT", "verified student information advances using NEXT")
	_assert((wizard.get_node("NameGradeSelect/Grade3") as BaseButton).disabled and not (wizard.get_node("NameGradeSelect/Grade3") as BaseButton).visible, "manual grade selection is hidden and disabled")
	var http_api := get_root().get_node_or_null("HttpApi")
	_assert(int(http_api.get("profile_request_count")) == 1, "Eight-digit Student ID passes local validation and performs one profile lookup")
	_assert(String(http_api.get("last_profile_request_path")).ends_with("00123456"), "Eight-digit Student ID is preserved in the profile lookup path")
	print("IDS_TO_NAME_GRADE: PASS")
	print("CANONICAL_PROFILE_LOCK: PASS")

	await _press(wizard.get_node("NameGradeSelect/Start") as BaseButton)
	_assert(int(http_api.get("start_request_count")) == 0, "NEXT opens world selection without starting playtime or gameplay")
	await _choose_new_game_start(wizard)
	if not await wait_for_scene(LOADING, 180):
		failures.append("New Game did not reach loading scene")
		_report_failure_and_quit("START_GAME")
		return
	print("START_GAME: PASS")
	if not await wait_for_scene(PLAYER_HOUSE, 300):
		failures.append("New Game did not reach player house")
		_report_failure_and_quit("PLAYER_HOUSE")
		return
	print("PLAYER_HOUSE: PASS")
	print("TUTORIAL_ROUTE: PASS")
	print("MALE_ROUTE: PASS")

	await _load_scene(MAIN_MENU)
	print("MAIN_MENU: PASS")
	var female_btn := current_scene.get_node("VBoxContainer/NewGameBtn") as Button
	await _press(female_btn)
	if not await wait_for_scene(NEW_GAME, 180):
		failures.append("Female route did not reach new_game scene")
		_report_failure_and_quit("FEMALE_ROUTE")
		return
	wizard = current_scene.get_node("TextureRect2")
	await _press(wizard.get_node("GenderSelect/FemaleBtn") as BaseButton)
	await _press(wizard.get_node("GenderSelect/GenderContinue") as BaseButton)
	await _wait_seconds(0.5)
	student_input = wizard.get_node("StudentParentId/StudentIdInput")
	parent_input = wizard.get_node("StudentParentId/ParentIdInput")
	_set_line_edit_text(student_input, "001234")
	_set_line_edit_text(parent_input, "654321")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	await _wait_seconds(0.5)
	_assert(wizard.get_node("NameGradeSelect").visible, "female route reaches the canonical confirmation step")
	_assert(int(http_api.get("profile_request_count")) == 2, "Existing six-digit Student ID still performs a compatible profile lookup")
	_assert(String(http_api.get("last_profile_request_path")).ends_with("001234"), "Existing six-digit Student ID is preserved in the profile lookup path")
	await _press(wizard.get_node("NameGradeSelect/Start") as BaseButton)
	await _choose_new_game_start(wizard)
	if not await wait_for_scene(LOADING, 180):
		failures.append("Female route did not reach loading scene")
		_report_failure_and_quit("FEMALE_ROUTE")
		return
	if not await wait_for_scene(PLAYER_HOUSE, 300):
		failures.append("Female route did not reach player house")
		_report_failure_and_quit("FEMALE_ROUTE")
		return
	print("FEMALE_ROUTE: PASS")

	await _load_scene(MAIN_MENU)
	await _press(current_scene.get_node("VBoxContainer/NewGameBtn") as BaseButton)
	if not await wait_for_scene(NEW_GAME, 180):
		failures.append("Back-navigation route did not reach new_game scene")
		_report_failure_and_quit("BACK_NAVIGATION")
		return
	wizard = current_scene.get_node("TextureRect2")
	await _press(wizard.get_node("GenderSelect/MaleBtn") as BaseButton)
	await _press(wizard.get_node("GenderSelect/GenderContinue") as BaseButton)
	await _wait_seconds(0.5)
	student_input = wizard.get_node("StudentParentId/StudentIdInput")
	parent_input = wizard.get_node("StudentParentId/ParentIdInput")
	_set_line_edit_text(student_input, "0012345")
	_set_line_edit_text(parent_input, "654321")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	await _wait_seconds(0.5)
	_assert(int(http_api.get("profile_request_count")) == 2, "Seven-digit Student ID is rejected before any profile HTTP request")
	var validation_label: Label = wizard.get_node("ValidationPanel/MarginContainer/ValidationLabel")
	_assert(validation_label.text == "Student ID: enter 8 digits. Existing 6-digit Student IDs are supported.", "Invalid Student ID guidance emphasizes the current eight-digit format and legacy compatibility")
	_set_line_edit_text(student_input, "001234")
	await _press(wizard.get_node("StudentParentId/NextBtn") as BaseButton)
	await _wait_seconds(0.5)
	_assert(wizard.get_node("NameGradeSelect").visible, "Legacy six-digit lookup continues through the canonical profile flow")
	var back_btn := current_scene.get_node("Button") as Button
	await _press(back_btn)
	await _wait_seconds(0.5)
	_assert(wizard.get_node("StudentParentId").visible, "Back from canonical confirmation returns to IDs")
	await _press(back_btn)
	await _wait_seconds(0.5)
	_assert(wizard.get_node("GenderSelect").visible, "Back from IDs returns to Gender")
	print("BACK_NAVIGATION: PASS")

	if failures.is_empty():
		print("NEW_GAME_ROUTE_TEST: PASS")
		quit(0)
		return
	_report_failure_and_quit("NEW_GAME_ROUTE_TEST")

func _choose_new_game_start(wizard: Node) -> void:
	var carousel := current_scene.get_node_or_null("NewGameWorldMapCarousel")
	_assert(carousel != null, "NEXT opens the approved world map carousel")
	if carousel == null:
		return
	var overlay := carousel.get_node_or_null("OverlayLayer") as CanvasLayer
	var start_button := carousel.get_node_or_null("OverlayLayer/OverlayRoot/SelectWorldButton") as Button
	_assert(overlay != null and start_button != null, "world selection exposes a START action")
	if overlay == null or start_button == null:
		return
	_assert(start_button.text == "START" and start_button.visible, "new game map action is START")
	carousel.call("_show_world", 1)
	_assert(start_button.disabled, "City of Knowledge remains locked for a fresh New Game")
	carousel.call("_select_current_world")
	_assert(overlay.visible, "attempting the locked world cannot close the map or start gameplay")
	carousel.call("_show_world", 0)
	_assert(not start_button.disabled, "eligible starting world enables START")
	await _press(start_button)


func _report_failure_and_quit(label: String) -> void:
	for failure in failures:
		push_error(failure)
	print(label + ": FAIL")
	print("NEW_GAME_ROUTE_TEST: FAIL")
	quit(1)

func _load_scene(path: String) -> bool:
	var result := change_scene_to_file(path)
	if result != OK:
		failures.append("scene change accepted: %s" % path)
		return false
	return await wait_for_scene(path, 180)

func wait_for_scene(expected_path: String, timeout_frames: int) -> bool:
	var deadline := Time.get_ticks_msec() + int(float(timeout_frames) * 1000.0 / 60.0)
	while Time.get_ticks_msec() < deadline:
		var current := current_scene
		if current != null and current.scene_file_path == expected_path:
			return true
		await create_timer(0.01).timeout
	var current := current_scene
	if current == null:
		print("wait_for_scene timeout: current scene is null; expected %s" % expected_path)
	else:
		print("wait_for_scene timeout: expected %s, got %s" % [expected_path, current.scene_file_path])
	return false

func _press(button: BaseButton) -> void:
	if button == null:
		failures.append("Attempted to press a null button")
		return
	button.pressed.emit()
	await process_frame
	await process_frame

func _set_line_edit_text(input: LineEdit, text_value: String) -> void:
	if input == null:
		failures.append("Attempted to set text on a null LineEdit")
		return
	input.text = text_value
	input.text_changed.emit(text_value)

func _type_characters(input: LineEdit, value: String) -> void:
	for character in value:
		var typed_value := input.text + character
		input.text = typed_value
		input.text_changed.emit(typed_value)
		await process_frame

func _wait_seconds(seconds: float) -> void:
	await create_timer(seconds).timeout

func _assert(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)

func get_game_state() -> Node:
	var root := get_root()
	if root == null:
		return null
	return root.get_node_or_null("GameState")
