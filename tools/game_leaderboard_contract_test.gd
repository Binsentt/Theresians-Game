extends Node

const RESULT_PATH := "user://game_leaderboard_contract_test_result.json"
var _failures: Array[String] = []
var _checks := 0


class LocalLeaderboardHttpStub extends Node:
	var requests: Array[Dictionary] = []
	var response: Dictionary = {}

	func request_get(path: String, params: Dictionary = {}, timeout_ms: int = -1) -> Dictionary:
		requests.append({"path": path, "params": params.duplicate(true), "timeout_ms": timeout_ms})
		return response.duplicate(true)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var startup_http := get_tree().root.get_node_or_null("HttpApi")
	if startup_http == null or not bool(startup_http.call("is_local_qa_profile_active")):
		_failures.append("Leaderboard contract runner did not start in local-only QA mode before autoloads.")
		_finish()
		return
	var remote_source := FileAccess.get_file_as_string("res://scripts/remote_sync.gd")
	var controller_source := FileAccess.get_file_as_string("res://scripts/leaderboard_scene_controller.gd")
	var scene_source := FileAccess.get_file_as_string("res://leaderboard_scene.tscn")
	var request_block := _function_block(remote_source, "func request_game_leaderboard")
	_expect(remote_source.contains("func request_game_leaderboard"), "RemoteSync must provide the public game leaderboard request.")
	_expect(request_block.contains("request_get(\"/api/game/leaderboard\")") and not request_block.contains("request_post"), "The public leaderboard uses its read-only GET endpoint.")
	_expect(not request_block.contains("session_id") and not request_block.contains("session_credential") and not request_block.contains("learning_cycle_version") and not request_block.contains("_has_active_playtime_lease"), "Viewing the leaderboard does not require an authenticated Student or playtime lease.")
	var projection_block := _function_block(remote_source, "func _sanitize_game_leaderboard_entries")
	_expect(projection_block.contains("display_name") and projection_block.contains("grade") and projection_block.contains("correct_answers"), "RemoteSync preserves the canonical name, grade, and total correct answers.")
	_expect(not projection_block.contains("progress_percentage") and not projection_block.contains("accuracy_rate"), "Public leaderboard projection does not expose unrelated progress or accuracy metrics.")
	_expect(not projection_block.contains("student_id") and not projection_block.contains("parent_id") and not projection_block.contains("email") and not projection_block.contains("session_credential"), "RemoteSync discards identifiers, email, and credentials.")
	_expect(projection_block.contains("slice(0, 6)"), "Game leaderboard must expose only the top six canonical entries in API order.")
	_expect(controller_source.contains("request_game_leaderboard"), "Leaderboard controller must request data through RemoteSync.")
	var row_projection := _function_block(controller_source, "func _normalized_row_data")
	_expect(row_projection.contains('entry.get("correct_answers"') and row_projection.contains("_format_correct_answer_count") and not row_projection.contains("progress_percentage"), "Leaderboard Game Score uses the canonical total-correct-answer field only.")
	_expect(controller_source.contains('_create_row_label("GameScore"'), "Leaderboard row displays the canonical Game Score field.")
	_expect(not controller_source.contains("/api/leaderboard/top-achievers"), "Leaderboard controller must not call a portal-only route directly.")
	_expect(controller_source.contains("_refresh_generation"), "Leaderboard controller must ignore older responses after a newer refresh.")
	_expect(controller_source.contains("No leaderboard records yet."), "An empty response uses the approved no-records state.")
	_expect(controller_source.contains("Leaderboard unavailable."), "Network failure uses the approved unavailable state.")
	_expect(scene_source.contains('text = "GAME SCORE"') and not scene_source.contains('text = "PERCENTAGE"'), "Leaderboard preserves the authored GAME SCORE column.")
	await _verify_public_get_without_identity()
	await _verify_grade_selector_and_pagination()
	_finish()


func _verify_public_get_without_identity() -> void:
	var http := get_tree().root.get_node_or_null("HttpApi")
	var remote_sync := get_tree().root.get_node_or_null("RemoteSync")
	var game_state := get_tree().root.get_node_or_null("GameState")
	_expect(http != null and remote_sync != null and game_state != null, "The safe runtime contract fixture has its required autoloads.")
	var http_api := get_tree().root.get_node_or_null("HttpApi")
	if http_api == null or remote_sync == null or game_state == null:
		return
	var previous_student_id: Variant = game_state.student_id
	var previous_parent_id: Variant = game_state.parent_id
	game_state.student_id = ""
	game_state.parent_id = ""
	http_api.name = "LeaderboardContractOriginalHttpApi"
	var stub := LocalLeaderboardHttpStub.new()
	stub.name = "HttpApi"
	stub.response = {
		"ok": true,
		"status": 200,
		"body": {"entries": [{
			"rank": 1,
			"display_name": "Public Name",
			"grade": "Grade 3",
			"correct_answers": 7,
			"student_id": "private-student-id",
			"parent_id": "private-parent-id",
			"email": "private@example.test",
			"session_credential": "private-credential",
		}]},
	}
	get_tree().root.add_child(stub)
	var result: Dictionary = await remote_sync.request_game_leaderboard()
	_expect(stub.requests.size() == 1, "One anonymous leaderboard refresh makes exactly one read request.")
	if not stub.requests.is_empty():
		_expect(stub.requests[0].get("path", "") == "/api/game/leaderboard", "RemoteSync requests the exact public leaderboard route.")
		_expect((stub.requests[0].get("params", {}) as Dictionary).is_empty(), "Anonymous leaderboard request carries no identity, session, or query parameters.")
	var entries: Array = result.get("entries", [])
	_expect(result.get("ok", false) and entries.size() == 1, "A logged-out player can receive public leaderboard rows.")
	if not entries.is_empty():
		_expect(entries[0] == {"rank": 1, "display_name": "Public Name", "grade": "Grade 3", "correct_answers": 7}, "RemoteSync keeps only rank, public name, grade, and canonical score evidence.")
	get_tree().root.remove_child(stub)
	stub.free()
	http_api.name = "HttpApi"
	game_state.student_id = previous_student_id
	game_state.parent_id = previous_parent_id



func _verify_grade_selector_and_pagination() -> void:
	var root := get_tree().root
	var http_api := root.get_node_or_null("HttpApi")
	if http_api == null:
		_expect(false, "Grade leaderboard UI test has a local HTTP stub target.")
		return
	http_api.name = "LeaderboardGradeOriginalHttpApi"
	var stub := LocalLeaderboardHttpStub.new()
	stub.name = "HttpApi"
	stub.response = {
		"ok": true,
		"status": 200,
		"body": {"entries": [{"rank": 1, "display_name": "Global QA Row", "grade": "Grade 2", "correct_answers": 30}]},
	}
	root.add_child(stub)
	var packed := load("res://leaderboard_scene.tscn") as PackedScene
	if packed == null:
		_expect(false, "Leaderboard scene fixture is available.")
		root.remove_child(stub)
		stub.free()
		http_api.name = "HttpApi"
		return
	var leaderboard := packed.instantiate() as Control
	root.add_child(leaderboard)
	await get_tree().process_frame
	_expect(leaderboard.get_node_or_null("LayoutCanvas/GradeRankingSelector") is OptionButton, "Actual leaderboard scene builds one grade dropdown outside all ranking rows.")
	_expect(leaderboard.get_node_or_null("LayoutCanvas/SelectGradeLabel") != null, "The grade dropdown has its SELECT GRADE label.")
	_expect(leaderboard.get_node_or_null("LayoutCanvas/LeaderboardBG/LeaderboardPageControls") != null, "Actual leaderboard scene builds pagination below the table.")
	_expect(stub.requests.size() == 1 and stub.requests[0].get("path", "") == "/api/game/leaderboard", "Only the existing public global leaderboard request is sent.")
	var grade_selector := leaderboard.get_node("LayoutCanvas/GradeRankingSelector") as OptionButton
	_expect(grade_selector.item_count == 6 and grade_selector.get_item_text(0) == "Grade 1" and grade_selector.get_item_text(5) == "Grade 6", "The dropdown contains exactly Grade 1 through Grade 6.")
	grade_selector.item_selected.emit(3)
	var unavailable := String((leaderboard.get_node("LayoutCanvas/LeaderboardBG/LeaderboardStatusLabel") as Label).text)
	_expect(unavailable == "Grade 4 rankings are currently unavailable.", "Grade-only API unavailability is concise, child-friendly, and never substitutes global results.")
	var page_label := leaderboard.get_node("LayoutCanvas/LeaderboardBG/LeaderboardPageControls/PageIndicator") as Label
	var previous := leaderboard.get_node("LayoutCanvas/LeaderboardBG/LeaderboardPageControls/PreviousPageButton") as Button
	var next := leaderboard.get_node("LayoutCanvas/LeaderboardBG/LeaderboardPageControls/NextPageButton") as Button
	_expect(page_label.text == "PAGE 1 / 1" and previous.disabled and next.disabled, "Unavailable grade rankings expose one accurate page and disabled controls.")
	_expect(stub.requests.size() == 1, "Changing grade does not issue an unsupported grade API request.")
	var synthetic: Array = []
	for rank in range(1, 13):
		synthetic.append({"rank": rank, "display_name": "Synthetic Grade 4 %02d" % rank, "grade": "Grade 4", "correct_answers": 200 - rank})
	_expect(bool(leaderboard.call("_set_grade_entries_for_qa", 4, synthetic)), "Editor-only QA fixture accepts twelve clearly synthetic rows.")
	var rows := leaderboard.get_node("LayoutCanvas/LeaderboardBG/LeaderboardRowsScroll/LeaderboardRows") as VBoxContainer
	_expect(rows.get_child_count() == 6, "Synthetic grade page displays no more than six rows.")
	if rows.get_child_count() == 6:
		_expect((rows.get_child(0).get_node("Rank") as Label).text == "#1" and (rows.get_child(5).get_node("Rank") as Label).text == "#6", "Synthetic page 1 preserves ranks 1 through 6.")
	_expect(page_label.text == "PAGE 1 / 2 • QA" and previous.disabled and not next.disabled, "Synthetic page 1 indicator and navigation states are correct.")
	if not next.disabled:
		next.pressed.emit()
	_expect(rows.get_child_count() == 6, "Synthetic page 2 displays six rows.")
	if rows.get_child_count() == 6:
		_expect((rows.get_child(0).get_node("Rank") as Label).text == "#7" and (rows.get_child(5).get_node("Rank") as Label).text == "#12", "Synthetic page 2 preserves ranks 7 through 12.")
	_expect(page_label.text == "PAGE 2 / 2 • QA" and not previous.disabled and next.disabled, "Synthetic page 2 indicator and navigation states are correct.")
	grade_selector.item_selected.emit(4)
	_expect(int(leaderboard.get("_selected_grade")) == 5 and int(leaderboard.get("_grade_page")) == 0, "Changing grade returns pagination to page 1.")
	_expect(rows.get_child_count() == 0 and previous.disabled and next.disabled, "A grade without authoritative results clears rows and disables paging.")
	_expect(page_label.text == "PAGE 1 / 1", "Unverified grades do not claim a second page exists.")
	_expect(stub.requests.size() == 1, "Synthetic pagination and grade switching make no extra API calls.")
	root.remove_child(leaderboard)
	leaderboard.free()
	root.remove_child(stub)
	stub.free()
	http_api.name = "HttpApi"

func _function_block(source: String, signature: String) -> String:
	var start := source.find(signature)
	if start < 0:
		return ""
	var next := source.find("\nfunc ", start + signature.length())
	return source.substr(start) if next < 0 else source.substr(start, next - start)


func _finish() -> void:
	var result := {"passed": _failures.is_empty(), "checks": _checks, "failures": _failures}
	var result_file := FileAccess.open(RESULT_PATH, FileAccess.WRITE)
	if result_file != null:
		result_file.store_string(JSON.stringify(result))
	if _failures.is_empty():
		print("game_leaderboard_contract_test: %d/%d passed" % [_checks, _checks])
		get_tree().quit(0)
		return
	for failure in _failures:
		push_error(failure)
	get_tree().quit(1)

func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
