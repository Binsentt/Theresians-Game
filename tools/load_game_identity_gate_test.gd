extends Node

const QA_SAVE_ROOT := "user://qa_local_saves"
const LOAD_SCENE := preload("res://load_game_scene.tscn")
const STUDENT_A := "88000011"
const STUDENT_B := "88000012"
const PARENT_A := "880011"

var _failures: Array[String] = []
var _checks := 0
var _qa_directory := ""
var _save_a := ""
var _save_b := ""
var _previous_save_directory := ""
var _load_scene: Control


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var http := get_node_or_null("/root/HttpApi")
	var remote := get_node_or_null("/root/RemoteSync")
	_assert(http != null and http.has_method("enable_local_qa_mode") and bool(http.call("enable_local_qa_mode", "http://127.0.0.1:5000")), "Load Game session test enables loopback-only HTTP QA mode")
	if remote != null and remote.has_method("enable_local_qa_mode"):
		remote.call("enable_local_qa_mode")
	_assert(remote != null and bool(remote.get("local_qa_only")), "Load Game session test blocks RemoteSync writes")
	if not _failures.is_empty():
		await _finish()
		return

	var run_id := "%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_qa_directory = "%s/load_session_%s" % [QA_SAVE_ROOT, run_id]
	_save_a = _qa_directory + "/save_student_a.json"
	_save_b = _qa_directory + "/save_student_b.json"
	if DirAccess.dir_exists_absolute(_absolute_path(_qa_directory)):
		_failures.append("Refusing to reuse an existing Load Game session QA directory")
		await _finish()
		return
	if DirAccess.make_dir_recursive_absolute(_absolute_path(_qa_directory)) != OK:
		_failures.append("Could not create the unique local QA directory")
		await _finish()
		return

	_previous_save_directory = String(GameState.get_save_directory())
	GameState.set_script(load("res://tools/load_game_ux_test_state.gd"))
	GameState.set("_save_directory", _qa_directory)
	var fixture_paths: Array[String] = [_save_a, _save_b]
	GameState.fixture_paths = fixture_paths
	GameState.clear_verified_player_session()
	_write_save(_save_a, STUDENT_A, PARENT_A, 100, "Synthetic Student A")
	_write_save(_save_b, STUDENT_B, "880012", 200, "Synthetic Student B")

	# Raw ID values alone must never unlock local saves.
	GameState.student_id = STUDENT_A
	GameState.parent_id = PARENT_A
	_load_scene = LOAD_SCENE.instantiate() as Control
	get_tree().root.add_child(_load_scene)
	get_tree().current_scene = _load_scene
	await get_tree().process_frame
	await get_tree().process_frame
	_assert(not bool(_load_scene.call("_has_valid_session_identity")), "Raw Student/Parent IDs without a verified session do not authorize Load Game")
	_assert(_load_scene.get_node_or_null("TextureRect/SavePanel/MarginContainer/Content/IdentityGate") == null, "Load Game does not prompt for credentials outside New Game")
	_assert(_load_scene.get_node_or_null("TextureRect/SavePanel/MarginContainer/Content/IdentityGate/IdentityFields/StudentIdInput") == null, "Load Game has no manual Student ID input")
	_assert(_rendered_paths().is_empty(), "Unauthenticated Load Game shows no saved-game records")
	var empty_label := _load_scene.get_node_or_null("TextureRect/SavePanel/MarginContainer/Content/EmptyLabel") as Label
	_assert(empty_label != null and empty_label.visible and empty_label.text.contains("Sign in from New Game"), "Unauthenticated empty state points to the existing sign-in flow")

	# Simulate the session that New Game creates after its canonical server profile validation.
	_assert(GameState.establish_verified_player_session(STUDENT_A, PARENT_A), "A valid synthetic QA session can be established")
	_load_scene.call("_refresh_save_list")
	await get_tree().process_frame
	await get_tree().process_frame
	var picker := _load_scene.get("_world_picker") as Node
	_assert(picker != null and picker.is_inside_tree(), "A verified session opens the world selection carousel")
	if picker != null:
		var select_button := picker.get_node_or_null("OverlayLayer/OverlayRoot/SelectWorldButton") as BaseButton
		_assert(select_button != null and not select_button.disabled, "The saved Oakleaf world can be selected")
		if select_button != null:
			select_button.pressed.emit()
			await get_tree().process_frame
			await get_tree().process_frame
	_assert(_rendered_paths() == [_save_a], "Verified Student A sees only Student A's saved game after choosing its world")
	_assert(GameState.peek_save_data(_save_b).is_empty(), "Student A cannot inspect Student B's save by direct path")
	_assert(GameState.load_save(_save_b, false).is_empty(), "Student A cannot load Student B's save by direct path")

	# If public identity state is changed after login, it no longer matches the verified session.
	GameState.student_id = STUDENT_B
	_load_scene.call("_refresh_save_list")
	await get_tree().process_frame
	_assert(not bool(_load_scene.call("_has_valid_session_identity")), "Changing the active Student ID invalidates the established session")
	_assert(_rendered_paths().is_empty(), "A mismatched identity exposes no saves")
	GameState.clear_verified_player_session()
	_assert(not GameState.has_verified_player_session(), "Clearing the verified session invalidates saved-game access")

	var new_game_source := FileAccess.get_file_as_string("res://scenes/texture_rect_2.gd")
	var profile_index := new_game_source.find("canonical_profile")
	var session_index := new_game_source.find("GameState.establish_verified_player_session")
	_assert(profile_index >= 0 and session_index > profile_index, "New Game validates the canonical server profile before establishing Load Game identity")
	await _finish()


func _write_save(path: String, student_id: String, parent_id: String, timestamp: int, player_name: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_failures.append("Could not create a synthetic QA save")
		return
	file.store_string(JSON.stringify({
		"save_version": GameState.SAVE_VERSION,
		"player_name": player_name,
		"gender": "female",
		"grade_level": "Grade 3",
		"student_id": student_id,
		"parent_id": parent_id,
		"scene_path": "res://scenes/oak_leaf_village.tscn",
		"current_task_index": 1,
		"save_timestamp": timestamp,
	}))
	file.close()


func _rendered_paths() -> Array[String]:
	var paths: Array[String] = []
	if not is_instance_valid(_load_scene):
		return paths
	var container := _load_scene.get_node_or_null("TextureRect/SavePanel/MarginContainer/Content/ScrollContainer/SavesContainer")
	if container == null:
		return paths
	for entry in container.get_children():
		paths.append(String(entry.get("save_path")))
	return paths


func _absolute_path(path: String) -> String:
	return ProjectSettings.globalize_path(path)


func _assert(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func _finish() -> void:
	if is_instance_valid(_load_scene):
		_load_scene.queue_free()
		await get_tree().process_frame
	for fixture_path in [_save_a, _save_b]:
		if fixture_path.begins_with(_qa_directory + "/") and FileAccess.file_exists(_absolute_path(fixture_path)):
			DirAccess.remove_absolute(_absolute_path(fixture_path))
	if not _qa_directory.is_empty() and _qa_directory.begins_with(QA_SAVE_ROOT + "/") and DirAccess.dir_exists_absolute(_absolute_path(_qa_directory)):
		DirAccess.remove_absolute(_absolute_path(_qa_directory))
	if not _previous_save_directory.is_empty():
		GameState.set("_save_directory", _previous_save_directory)
	GameState.clear_verified_player_session()
	var report := {"passed": _checks - _failures.size(), "failed": _failures.size(), "failures": _failures}
	var report_file := FileAccess.open("user://load_game_identity_gate_test_result.json", FileAccess.WRITE)
	if report_file != null:
		report_file.store_string(JSON.stringify(report, "\t"))
		report_file.close()
	if _failures.is_empty():
		print("LOAD_GAME_VERIFIED_SESSION_TEST: PASS (%d/%d)" % [_checks, _checks])
	else:
		for failure in _failures:
			push_error(failure)
		print("LOAD_GAME_VERIFIED_SESSION_TEST: FAIL (%d/%d passed)" % [_checks - _failures.size(), _checks])
	get_tree().quit(0 if _failures.is_empty() else 1)
