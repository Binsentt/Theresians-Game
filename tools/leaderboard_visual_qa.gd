extends Control

class LocalRemoteStub extends Node:
	var request_count := 0

	func request_game_leaderboard() -> Dictionary:
		request_count += 1
		return {"ok": true, "entries": []}


const VIEWPORT_CASES: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1440, 720),
	Vector2i(1560, 720),
	Vector2i(1600, 720),
	Vector2i(1280, 800),
	Vector2i(1024, 768),
	Vector2i(1200, 800),
]

var _leaderboard: Control
var _remote_stub: LocalRemoteStub
var _failures: Array[String] = []
var _captures: Array[Dictionary] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var http_api := get_tree().root.get_node_or_null("HttpApi")
	if http_api == null or not http_api.has_method("enable_local_qa_mode"):
		_failures.append("LOCAL_QA_HTTP_API_UNAVAILABLE")
		_write_report()
		return
	if http_api.has_method("set"):
		http_api.set("qa_local_profile_active", true)
	http_api.call("enable_local_qa_mode", "http://127.0.0.1:5000")
	var real_remote := get_tree().root.get_node_or_null("RemoteSync")
	if real_remote != null:
		real_remote.name = "LeaderboardVisualOriginalRemoteSync"
	_remote_stub = LocalRemoteStub.new()
	_remote_stub.name = "RemoteSync"
	get_tree().root.add_child(_remote_stub)

	_leaderboard = _create_leaderboard(get_viewport())
	if _leaderboard == null:
		_write_report()
		return
	await get_tree().process_frame
	await get_tree().process_frame
	var entries := _synthetic_entries()
	if not bool(_leaderboard.call("_set_grade_entries_for_qa", 1, entries)):
		_failures.append("SYNTHETIC_FIXTURE_REJECTED")
		_write_report()
		return
	_assert_selector_and_rows(_leaderboard)
	_assert_page_buttons(_leaderboard, true, false)
	await _capture_current_view("leaderboard_page1_synthetic")

	var dropdown := _leaderboard.get("_grade_selector") as OptionButton
	if dropdown == null:
		_failures.append("GRADE_SELECTOR_MISSING")
	else:
		dropdown.show_popup()
		await RenderingServer.frame_post_draw
		_capture_image(get_viewport().get_texture().get_image(), "leaderboard_grade_options_open")
		if dropdown.get_popup() != null:
			dropdown.get_popup().hide()
			await RenderingServer.frame_post_draw

	_leaderboard.call("_on_page_requested", 1)
	_assert_page_rows(_leaderboard, 7)
	_assert_page_buttons(_leaderboard, false, true)
	await _capture_current_view("leaderboard_page2_synthetic")

	_leaderboard.call("_on_grade_selected", 4)
	_assert_unavailable_state(_leaderboard)
	await _capture_current_view("leaderboard_grade_unavailable")
	_leaderboard.set("_selected_grade", 0)
	_leaderboard.call("_set_empty_state")
	await _capture_current_view("leaderboard_empty_state")
	_leaderboard.call("_set_connection_error_state")
	await _capture_current_view("leaderboard_connection_unavailable")

	for viewport_size in VIEWPORT_CASES:
		await _capture_subviewport_case(viewport_size, entries)

	_leaderboard.call("_on_grade_selected", 1)
	_leaderboard.call("_set_grade_entries_for_qa", 1, entries)
	await RenderingServer.frame_post_draw
	_write_report()


func _create_leaderboard(target_viewport: Viewport) -> Control:
	var packed := load("res://leaderboard_scene.tscn") as PackedScene
	if packed == null:
		_failures.append("LEADERBOARD_SCENE_FAILED_TO_LOAD")
		return null
	var instance := packed.instantiate() as Control
	if instance == null:
		_failures.append("LEADERBOARD_INSTANCE_FAILED")
		return null
	instance.name = "LeaderboardPreview"
	if target_viewport == get_viewport():
		add_child(instance)
	else:
		target_viewport.add_child(instance)
	return instance


func _synthetic_entries() -> Array:
	var entries: Array = []
	for rank in range(1, 13):
		entries.append({
			"rank": rank,
			"display_name": "Synthetic Player %02d" % rank,
			"grade": "Grade 1",
			"correct_answers": 250 - rank * 7,
		})
	return entries


func _capture_subviewport_case(viewport_size: Vector2i, entries: Array) -> void:
	var container := SubViewportContainer.new()
	container.name = "LeaderboardViewportCase"
	container.position = Vector2.ZERO
	container.size = Vector2(viewport_size)
	container.stretch = false
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var subviewport := SubViewport.new()
	subviewport.name = "RenderedCase"
	subviewport.size = viewport_size
	subviewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	subviewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	container.add_child(subviewport)
	add_child(container)
	var board := _create_leaderboard(subviewport)
	await get_tree().process_frame
	await get_tree().process_frame
	if board == null or not bool(board.call("_set_grade_entries_for_qa", 1, entries)):
		_failures.append("VIEWPORT_FIXTURE_FAILED_%dx%d" % [viewport_size.x, viewport_size.y])
	else:
		await RenderingServer.frame_post_draw
		_check_viewport_geometry(board, viewport_size)
		var image := subviewport.get_texture().get_image()
		if image.get_width() != viewport_size.x or image.get_height() != viewport_size.y:
			_failures.append("VIEWPORT_DIMENSIONS_MISMATCH_%dx%d:%dx%d" % [viewport_size.x, viewport_size.y, image.get_width(), image.get_height()])
		_capture_image(image, "leaderboard_closed_%dx%d" % [viewport_size.x, viewport_size.y])
	container.queue_free()
	await get_tree().process_frame


func _check_viewport_geometry(board: Control, viewport_size: Vector2i) -> void:
	var layout := board.get_node("LayoutCanvas") as Control
	var background := board.get_node("LayoutCanvas/LeaderboardBG") as Control
	var selector := board.get_node("LayoutCanvas/GradeRankingSelector") as Control
	var select_label := board.get_node("LayoutCanvas/SelectGradeLabel") as Control
	var rows_scroll := board.get_node("LayoutCanvas/LeaderboardBG/LeaderboardRowsScroll") as Control
	var pager := board.get_node("LayoutCanvas/LeaderboardPageControls") as Control
	var scale_y := layout.scale.y
	var grid_top := background.get_global_rect().position.y + 19.0 * scale_y
	var selection_bottom := maxf(selector.get_global_rect().end.y, select_label.get_global_rect().end.y)
	if selection_bottom > grid_top:
		_failures.append("SELECTOR_TABLE_OVERLAP_%dx%d" % [viewport_size.x, viewport_size.y])
	if pager.get_global_rect().position.y < rows_scroll.get_global_rect().end.y + 8.0 * scale_y:
		_failures.append("PAGINATION_ROWS_OVERLAP_%dx%d" % [viewport_size.x, viewport_size.y])
	var viewport_rect := Rect2(Vector2.ZERO, Vector2(viewport_size))
	if not viewport_rect.encloses(selector.get_global_rect()):
		_failures.append("SELECTOR_OUT_OF_BOUNDS_%dx%d" % [viewport_size.x, viewport_size.y])
	if not viewport_rect.encloses(pager.get_global_rect()):
		_failures.append("PAGINATION_OUT_OF_BOUNDS_%dx%d" % [viewport_size.x, viewport_size.y])
	var rows := board.get_node("LayoutCanvas/LeaderboardBG/LeaderboardRowsScroll/LeaderboardRows") as VBoxContainer
	if rows.get_child_count() != 6:
		_failures.append("VISIBLE_ROW_COUNT_%dx%d:%d" % [viewport_size.x, viewport_size.y, rows.get_child_count()])


func _assert_selector_and_rows(board: Control) -> void:
	var selector := board.get_node("LayoutCanvas/GradeRankingSelector") as OptionButton
	if selector.item_count != 6:
		_failures.append("GRADE_OPTION_COUNT:%d" % selector.item_count)
	for index in range(6):
		if selector.get_item_text(index) != "Grade %d" % (index + 1):
			_failures.append("GRADE_OPTION_ORDER:%d" % index)
	_assert_page_rows(board, 1)


func _assert_page_rows(board: Control, first_rank: int) -> void:
	var rows := board.get_node("LayoutCanvas/LeaderboardBG/LeaderboardRowsScroll/LeaderboardRows") as VBoxContainer
	if rows.get_child_count() != 6:
		_failures.append("PAGE_ROW_COUNT:%d" % rows.get_child_count())
		return
	for index in range(6):
		var row := rows.get_child(index) as HBoxContainer
		var rank_label := row.get_node("Rank") as Label
		var name_label := row.get_node("DisplayName") as Label
		if rank_label.text != "#%d" % (first_rank + index):
			_failures.append("PAGE_RANK_SEQUENCE:%d" % (first_rank + index))
		if name_label.text != "Synthetic Player %02d" % (first_rank + index):
			_failures.append("PAGE_NAME_SEQUENCE:%d" % (first_rank + index))


func _assert_page_buttons(board: Control, previous_disabled: bool, next_disabled: bool) -> void:
	var previous := board.get_node("LayoutCanvas/LeaderboardPageControls/PreviousPageButton") as Button
	var next := board.get_node("LayoutCanvas/LeaderboardPageControls/NextPageButton") as Button
	if previous.disabled != previous_disabled or next.disabled != next_disabled:
		_failures.append("PAGINATION_BUTTON_STATE_MISMATCH")


func _assert_unavailable_state(board: Control) -> void:
	var status := board.get_node("LayoutCanvas/LeaderboardBG/LeaderboardStatusLabel") as Label
	var indicator := board.get_node("LayoutCanvas/LeaderboardPageControls/PageIndicator") as Label
	if not status.visible or status.text != "Grade 4 rankings are currently unavailable.":
		_failures.append("UNAVAILABLE_MESSAGE_NOT_CONCISE")
	if indicator.text != "PAGE 1 / 1":
		_failures.append("UNAVAILABLE_PAGE_COUNT_INACCURATE")
	_assert_page_buttons(board, true, true)


func _capture_current_view(file_stem: String) -> void:
	await RenderingServer.frame_post_draw
	_capture_image(get_viewport().get_texture().get_image(), file_stem)


func _capture_image(image: Image, file_stem: String) -> void:
	var output_dir := ProjectSettings.globalize_path("user://qa_test_artifacts")
	DirAccess.make_dir_recursive_absolute(output_dir)
	var path := output_dir.path_join(file_stem + ".png")
	var result := image.save_png(path)
	if result != OK:
		_failures.append("SCREENSHOT_SAVE_FAILED:" + file_stem)
		return
	_captures.append({"file": file_stem + ".png", "width": image.get_width(), "height": image.get_height()})


func _write_report() -> void:
	var report := {
		"status": "PASS" if _failures.is_empty() else "FAIL",
		"network": "stubbed",
		"fixture_data": "synthetic_only",
		"viewport_count": VIEWPORT_CASES.size(),
		"captures": _captures,
		"failures": _failures,
		"remote_stub_requests": _remote_stub.request_count if _remote_stub != null else -1,
	}
	var output_dir := ProjectSettings.globalize_path("user://qa_test_artifacts")
	DirAccess.make_dir_recursive_absolute(output_dir)
	var output_path := output_dir.path_join("leaderboard_visual_qa_report.json")
	var file := FileAccess.open(output_path, FileAccess.WRITE)
	if file == null:
		push_error("LEADERBOARD_QA_REPORT_WRITE_FAILED")
	else:
		file.store_string(JSON.stringify(report, "  "))
		file.close()
	print("LEADERBOARD_VISUAL_QA=" + str(report["status"]) + "; viewports=%d; captures=%d; failures=%d; networking=stubbed" % [VIEWPORT_CASES.size(), _captures.size(), _failures.size()])
	if not _failures.is_empty():
		push_error("LEADERBOARD_VISUAL_QA_FAILURES:" + ",".join(_failures))
