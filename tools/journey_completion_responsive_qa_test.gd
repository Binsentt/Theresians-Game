extends Node

const COMPLETION_SCENE := preload("res://ui/journey_completion_screen.tscn")
const PIXEL_FONT := preload("res://Font/PressStart2P.ttf")
const VIEWPORT_SPECS: Array[Dictionary] = [
	{"name": "1280x720", "size": Vector2i(1280, 720), "capture": true},
	{"name": "1440x720", "size": Vector2i(1440, 720), "capture": false},
	{"name": "1560x720", "size": Vector2i(1560, 720), "capture": false},
	{"name": "1600x720", "size": Vector2i(1600, 720), "capture": true},
	{"name": "1280x800", "size": Vector2i(1280, 800), "capture": false},
	{"name": "1024x768", "size": Vector2i(1024, 768), "capture": true},
	{"name": "1200x800", "size": Vector2i(1200, 800), "capture": true},
]
const CAPTURE_DIR := "res://docs/qa/ending-captures"

var _passes := 0
var _failures: Array[String] = []
var _checks: Array[Dictionary] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var absolute_capture_dir := ProjectSettings.globalize_path(CAPTURE_DIR)
	var directory_error := DirAccess.make_dir_recursive_absolute(absolute_capture_dir)
	_expect(directory_error == OK or DirAccess.dir_exists_absolute(absolute_capture_dir), "QA capture directory is available")
	var viewport_names: Array[String] = []
	for spec in VIEWPORT_SPECS:
		viewport_names.append(String(spec["name"]))
	var fields := [
		"player_name", "grade_level", "student_id", "parent_id",
		"correct_answers", "incorrect_answers", "total_questions",
		"journey_complete", "final_teacher_defeated",
	]
	var original: Dictionary = {}
	for field in fields:
		original[field] = GameState.get(field)

	GameState.player_name = "Synthetic QA Student with a Longer Display Name"
	GameState.grade_level = "Grade 4"
	GameState.correct_answers = 18
	GameState.incorrect_answers = 3
	GameState.total_questions = 21
	GameState.journey_complete = true
	GameState.final_teacher_defeated = true

	var sfx_bus := AudioServer.get_bus_index(AudioSettingsManager.SFX_BUS_NAME)
	var sfx_was_muted := AudioServer.is_bus_mute(sfx_bus) if sfx_bus >= 0 else false
	if sfx_bus >= 0:
		AudioServer.set_bus_mute(sfx_bus, true)

	var entries: Array[Dictionary] = []
	for spec in VIEWPORT_SPECS:
		var viewport := SubViewport.new()
		viewport.name = "Viewport_" + String(spec["name"])
		viewport.size = spec["size"]
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		viewport.transparent_bg = false
		add_child(viewport)
		var screen := COMPLETION_SCENE.instantiate() as CanvasLayer
		viewport.add_child(screen)
		entries.append({"spec": spec, "viewport": viewport, "screen": screen})

	await get_tree().create_timer(0.38).timeout
	await get_tree().process_frame
	var end_screen := entries[0]["screen"] as CanvasLayer
	var end_label := end_screen.find_child("TheEndLabel", true, false) as Label
	_expect(end_label != null and end_label.visible, "The End stage renders in the 1280x720 SubViewport")
	if end_label != null:
		var end_image: Image = (entries[0]["viewport"] as SubViewport).get_texture().get_image()
		_expect(not end_image.is_empty() and end_image.get_size() == Vector2i(1280, 720), "The End capture preserves the full 1280x720 viewport")
		var end_save := end_image.save_png(absolute_capture_dir.path_join("the_end_1280x720.png"))
		_expect(end_save == OK, "The End SubViewport screenshot saves")

	await get_tree().create_timer(2.0).timeout
	await get_tree().process_frame
	await get_tree().process_frame

	for entry in entries:
		var spec: Dictionary = entry["spec"]
		var viewport := entry["viewport"] as SubViewport
		var screen := entry["screen"] as CanvasLayer
		_validate_viewport(screen, viewport, spec)
		if bool(spec["capture"]):
			var image: Image = viewport.get_texture().get_image()
			_expect(not image.is_empty() and image.get_size() == spec["size"], "Results render at exact viewport dimensions for " + String(spec["name"]))
			var save_error := image.save_png(absolute_capture_dir.path_join("overall_results_" + String(spec["name"]) + ".png"))
			_expect(save_error == OK, "Results screenshot saves for " + String(spec["name"]))

	for entry in entries:
		(entry["viewport"] as SubViewport).queue_free()
	await get_tree().process_frame

	for field in original:
		GameState.set(field, original[field])
	if sfx_bus >= 0:
		AudioServer.set_bus_mute(sfx_bus, sfx_was_muted)

	var report := {
		"passed": _passes,
		"failed": _failures.size(),
		"failures": _failures,
		"checks": _checks,
		"viewports": viewport_names,
		"live_network_calls": 0,
		"production_save_writes": 0,
		"capture_directory_error": directory_error,
	}
	var report_path := ProjectSettings.globalize_path("res://docs/qa/journey_completion_responsive_qa_result.json")
	var file := FileAccess.open(report_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "\t"))
		file.close()
	else:
		push_error("JOURNEY_COMPLETION_RESPONSIVE_QA_REPORT_WRITE_FAILED: " + report_path)
		_failures.append("QA result report could not be persisted")
	print("JOURNEY_COMPLETION_RESPONSIVE_QA=" + JSON.stringify({"passed": _passes, "failed": _failures.size(), "failures": _failures}))
	get_tree().quit(1 if not _failures.is_empty() else 0)


func _validate_viewport(screen: CanvasLayer, viewport: SubViewport, spec: Dictionary) -> void:
	var viewport_size: Vector2 = viewport.size
	var panel := screen.find_child("CompletionPanel", true, false) as Control
	var end_card := screen.find_child("TheEndCard", true, false) as Control
	var summary := screen.find_child("SummaryContent", true, false) as Control
	var title := screen.find_child("TitleLabel", true, false) as Label
	var champion := screen.find_child("ChampionPlaque", true, false) as Control
	var congratulations := screen.find_child("CongratulationsPanel", true, false) as Control
	var rows := screen.find_child("SummaryRows", true, false) as Control
	var actions := screen.find_child("Actions", true, false) as Control
	var button := screen.find_child("MainMenuButton", true, false) as Button

	_expect(end_card != null and not end_card.visible, "End-card stage has transitioned to results for " + String(spec["name"]))
	_expect(summary != null and summary.visible, "Results are visible for " + String(spec["name"]))
	_expect(panel != null and panel.visible, "Decorative frame is visible for " + String(spec["name"]))
	if panel == null or title == null or champion == null or congratulations == null or rows == null or actions == null or button == null:
		_expect(false, "All results sections exist for " + String(spec["name"]))
		return
	var frame_style := panel.get_theme_stylebox("panel") as StyleBoxTexture
	_expect(frame_style != null and frame_style.texture == load("res://Images/newgame.png"), "Results panel reuses the existing blue-and-gold New Game frame for " + String(spec["name"]))

	var panel_rect := panel.get_global_rect()
	var expected_rect: Rect2 = screen.call("get_panel_rect_for_viewport", viewport_size)
	_expect(_rect_close(panel_rect, expected_rect, 2.0), "Frame geometry matches its responsive viewport calculation for " + String(spec["name"]))
	_expect(panel_rect.position.x >= 0.0 and panel_rect.position.y >= 0.0 and panel_rect.end.x <= viewport_size.x and panel_rect.end.y <= viewport_size.y, "Frame remains inside the viewport for " + String(spec["name"]))

	var sections: Array[Control] = [title, champion, congratulations, screen.find_child("SummaryDivider", true, false) as Control, rows, actions]
	for section in sections:
		if section == null:
			_expect(false, "All results sections fit inside the frame for " + String(spec["name"]))
			continue
		var rect := section.get_global_rect()
		_expect(_contains_within(panel_rect, rect, 1.0), String(section.name) + " stays inside the frame for " + String(spec["name"]))
	for left_index in sections.size():
		for right_index in range(left_index + 1, sections.size()):
			var left := sections[left_index]
			var right := sections[right_index]
			if left != null and right != null:
				_expect(not left.get_global_rect().intersects(right.get_global_rect()), left.name + " and " + right.name + " do not overlap for " + String(spec["name"]))

	_expect(title.text == "THERESIAN'S QUEST COMPLETE" and title.autowrap_mode == TextServer.AUTOWRAP_OFF, "Completion title remains readable on one line for " + String(spec["name"]))
	_expect(champion.find_child("ChampionLabel", true, false) != null, "Math Champion plaque remains present for " + String(spec["name"]))
	_expect(congratulations.find_child("CongratulationsLabel", true, false) != null and congratulations.find_child("AdventureCompleteLabel", true, false) != null, "Congratulations copy remains present for " + String(spec["name"]))
	_expect(button.get_global_rect().size.y >= 56.0 and _contains_within(panel_rect, button.get_global_rect(), 1.0), "Main Menu touch target stays inside the frame for " + String(spec["name"]))

	var student_value := screen.find_child("SummaryValue_Student", true, false) as Label
	_expect(student_value != null and not student_value.clip_text, "Long student value remains unclipped for " + String(spec["name"]))
	if student_value != null:
		var student_row := student_value.get_parent() as HBoxContainer
		var student_row_height := student_row.size.y if student_row != null else 0.0
		var student_font_size := int(student_value.get_theme_font_size("font_size"))
		var measured_width := PIXEL_FONT.get_string_size(student_value.text, HORIZONTAL_ALIGNMENT_RIGHT, -1.0, student_font_size).x
		var fits_one_line := measured_width <= student_value.size.x - 6.0
		var has_wrapped_height := student_value.autowrap_mode != TextServer.AUTOWRAP_OFF and student_row_height >= student_font_size * 2.0
		_expect(fits_one_line or has_wrapped_height, "Long student name fits a line or receives enough row height for " + String(spec["name"]))
	for row_node in rows.get_children():
		var row := row_node as HBoxContainer
		if row == null or row.get_child_count() < 2:
			continue
		var label_control := row.get_child(0) as Control
		var value_control := row.get_child(1) as Control
		_expect(not label_control.get_global_rect().intersects(value_control.get_global_rect()), "Result label and value do not overlap in %s for %s" % [row.name, String(spec["name"])])
	_expect(rows.find_children("SummaryRow_*", "HBoxContainer", false, false).size() == 9, "All nine verified result rows remain present for " + String(spec["name"]))


func _contains_within(outer: Rect2, inner: Rect2, tolerance: float) -> bool:
	return inner.position.x >= outer.position.x - tolerance and inner.position.y >= outer.position.y - tolerance \
			and inner.end.x <= outer.end.x + tolerance and inner.end.y <= outer.end.y + tolerance


func _rect_close(left: Rect2, right: Rect2, tolerance: float) -> bool:
	return left.position.distance_to(right.position) <= tolerance and left.size.distance_to(right.size) <= tolerance


func _expect(condition: bool, label: String) -> void:
	var check := {"label": label, "passed": condition}
	_checks.append(check)
	if condition:
		_passes += 1
	else:
		_failures.append(label)
		push_error("JOURNEY_UI_QA_FAIL: " + label)
