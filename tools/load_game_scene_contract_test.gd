extends SceneTree

const MAIN_MENU_SCENE_PATH := "res://scenes/main_menu.tscn"
const LOAD_GAME_BUTTON_SCRIPT_PATH := "res://scripts/load_game_btn.gd"
const LOAD_GAME_SCRIPT_PATH := "res://scripts/load_game_scene.gd"
const LOAD_GAME_SCENE_PATHS := [
	"res://load_game_scene.tscn",
	"res://scenes/load_game_scene.tscn",
]

var _failures: Array[String] = []


func _init() -> void:
	_assert_main_menu_route()
	for scene_path in LOAD_GAME_SCENE_PATHS:
		_assert_load_game_scene_contract(scene_path)
	_assert_verified_session_boundary()
	if _failures.is_empty():
		print("LOAD_GAME_SCENE_CONTRACT_TEST: PASS")
		quit(0)
		return
	for failure in _failures:
		push_error(failure)
	print("LOAD_GAME_SCENE_CONTRACT_TEST: FAIL")
	quit(1)


func _assert_main_menu_route() -> void:
	var main_menu_source := FileAccess.get_file_as_string(MAIN_MENU_SCENE_PATH)
	var load_button_source := FileAccess.get_file_as_string(LOAD_GAME_BUTTON_SCRIPT_PATH)
	_assert(main_menu_source.contains('[node name="LoadGameBtn" type="Button" parent="VBoxContainer"'), "Main Menu serializes its Load Game button")
	_assert(main_menu_source.contains('path="res://scripts/load_game_btn.gd"'), "Main Menu uses the Load Game button script")
	_assert(load_button_source.contains('target_scene: String = "res://load_game_scene.tscn"'), "Load Game button resolves to the canonical root scene")


func _assert_load_game_scene_contract(scene_path: String) -> void:
	var source := FileAccess.get_file_as_string(scene_path)
	_assert(not source.is_empty(), "%s source is readable" % scene_path)
	if scene_path == "res://scenes/load_game_scene.tscn":
		_assert(
			source.contains('path="res://load_game_scene.tscn"') and source.contains('instance=ExtResource("1_load_game")'),
			"Compatibility Load Game scene inherits the canonical scene"
		)
		return
	_assert(source.contains('[node name="DeleteSaveConfirmation" type="ConfirmationDialog" parent="."'), "Canonical Load Game provides its individual-delete confirmation")
	_assert(source.contains('[node name="DeleteAllSaveConfirmation" type="ConfirmationDialog" parent="."'), "Canonical Load Game provides its delete-all confirmation")
	_assert(source.contains('dialog_text = "Delete this save?"') and source.contains('dialog_text = "Delete all saved games? This cannot be undone."'), "Load Game confirmations explain the specific destructive action")
	_assert(source.contains('[node name="SavesContainer" type="VBoxContainer" parent="TextureRect/SavePanel/MarginContainer/Content/ScrollContainer"'), "Canonical Load Game provides the save-list container")
	_assert(not source.contains("IdentityGate") and not source.contains("StudentIdInput") and not source.contains("ParentIdInput") and not source.contains("VerifyButton"), "Load Game does not collect Student or Parent credentials outside the established New Game sign-in flow")


func _assert_verified_session_boundary() -> void:
	var controller := FileAccess.get_file_as_string(LOAD_GAME_SCRIPT_PATH)
	var new_game_source := FileAccess.get_file_as_string("res://scenes/texture_rect_2.gd")
	var session_guard_start := controller.find("func _has_valid_session_identity()")
	var session_guard_end := controller.find("func _on_save_selected", session_guard_start)
	var session_guard := controller.substr(session_guard_start, session_guard_end - session_guard_start) if session_guard_start >= 0 and session_guard_end > session_guard_start else ""
	_assert(session_guard.contains("GameState.has_verified_player_session()"), "Save listing and actions require the in-memory session established by verified New Game login")
	_assert(session_guard.contains("is_valid_existing_student_id") and session_guard.contains("is_valid_six_digit_id"), "Verified session also requires valid Student and Parent identifiers")
	var profile_validation_index := new_game_source.find("canonical_profile")
	var session_establish_index := new_game_source.find("GameState.establish_verified_player_session")
	_assert(profile_validation_index >= 0 and session_establish_index > profile_validation_index, "New Game validates the server's canonical profile before establishing the local Load Game session")
	_assert(controller.contains("Sign in from New Game to view your saved games."), "Unauthenticated Load Game state directs players to the existing sign-in flow")


func _assert(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
