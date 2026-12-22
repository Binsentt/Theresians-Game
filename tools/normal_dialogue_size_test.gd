extends "res://tools/tutorial_layout_lifecycle_test.gd"

const NORMAL_RESULT := "user://qa_test_artifacts/normal_dialogue_runtime.json"
const DIALOGUE_PAGINATOR := preload("res://scripts/dialogue_paginator.gd")
const LONG_FIXTURE := "This longer dialogue checks that every word stays readable inside the original padded box. The shared container must wrap the text and keep its bottom margin without covering the action button."
var normal_observed: Array[Dictionary] = []
var pagination_contract_checked := false

func _run() -> void:
	# Keep project autoload singletons alive. Gameplay scenes call HttpApi from
	# _ready(), so freeing it makes this fixture crash while entering a scene.
	# An empty base URL and disabled transport keep the fixture fully offline.
	var http_api := get_node_or_null("/root/HttpApi")
	if http_api != null:
		http_api.set("base_url", "")
		http_api.set("local_qa_only", false)
		http_api.set("android_qa_mode", true)
		http_api.process_mode = Node.PROCESS_MODE_DISABLED
	var remote_sync := get_node_or_null("/root/RemoteSync")
	if remote_sync != null:
		remote_sync.process_mode = Node.PROCESS_MODE_DISABLED
	var question_provider := get_node_or_null("/root/QuestionProvider")
	if question_provider != null:
		question_provider.process_mode = Node.PROCESS_MODE_DISABLED
	state = get_node("/root/GameState")
	state.set_script(load("res://tools/preservation_regression_state.gd"))
	state.fixture_path = "user://saves/normal_dialogue_%d.json" % Time.get_ticks_usec()
	inputs = get_node("/root/InputManager")
	interactions = get_node("/root/InteractionManager")
	get_tree().current_scene = null
	for scene_path in [OAK, TEACHER]:
		await _normal_scene(scene_path)
	await _silent_maps()
	await _world_dialogue("Bandit")
	await _tutorial_layout_at(Vector2i(844, 390))
	var failed := checks.filter(func(check: Dictionary) -> bool: return not check.passed).size()
	var result := {"passed":checks.size() - failed, "failed":failed, "checks":checks,
		"normal":normal_observed, "shared_world":observed, "tutorial":tutorial_observations, "pointer_events":pointer_events,
		"canonical_root":ProjectSettings.globalize_path("res://"), "live_network_calls":0}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://qa_test_artifacts"))
	var output := FileAccess.open(NORMAL_RESULT, FileAccess.WRITE)
	output.store_string(JSON.stringify(result, "\t") + "\n")
	output.close()
	print("NORMAL_DIALOGUE_SIZE_TEST " + JSON.stringify({"passed":checks.size() - failed, "failed":failed}))
	get_tree().quit(1 if failed else 0)

func _normal_scene(scene_path: String) -> void:
	state.start_new_game(PROFILE, false)
	state.complete_tutorial_activity()
	state.current_task_index = 1
	var scene := await _load(scene_path)
	var player := get_tree().get_first_node_in_group("player_character") as Node2D
	for actor in scene.find_children("*", "CharacterBody2D", true, false):
		actor.set_physics_process(false)
	var panel := scene.get_node("CanvasLayer/DialoguePanel") as Control
	var ui := scene.get_node("CanvasLayer/Panel")
	var label := panel.get_node("DialogueLabel") as Label
	var nameplate := scene.get_node("CanvasLayer/DialogueNameplate") as PanelContainer
	var speaker_label := nameplate.get_node("SpeakerNameLabel") as Label
	var style := panel.get_theme_stylebox("panel")
	var font := label.get_theme_font("font")
	if not pagination_contract_checked:
		pagination_contract_checked = true
		_verify_pagination_contract(font, label.get_theme_font_size("font_size"), panel.size.x - 56.0)
	var expected_width: float = scene.get_viewport_rect().size.x * 0.67
	var expected_height: float = scene.get_viewport_rect().size.y * 0.20
	var actors := ["Teacher"] if scene_path == TEACHER else ["girl_npc", "NPC", "villager-female", "NPC1"]
	for actor_name in actors:
		player.global_position = Vector2(-4000, -4000)
		var actor := scene.get_node(actor_name)
		var dialogue_source := actor.get_node_or_null("Visual") as Node if scene_path == OAK else actor
		await _physics(4)
		var area := actor.find_child("Area2D2" if scene_path == TEACHER else "Area2D", true, false)
		var sensor := area.get_node_or_null("CollisionShape2D") as Node2D if area != null else null
		_expect(sensor != null, actor_name + " existing interaction sensor found")
		if sensor == null:
			continue
		player.global_position = sensor.global_position
		await _physics(5)
		_touch(scene, true)
		await _frames(12)
		_expect(ui.is_dialogue_active() and ui.get_dialogue_line_index() == 0, scene_path + "/" + actor_name + " held opening press leaves first line intact")
		_touch(scene, false)
		await _frames(3)
		if scene_path == OAK:
			var expected_speaker := String(dialogue_source.get("npc_display_name")) if dialogue_source != null else ""
			_expect(not expected_speaker.is_empty() and nameplate.visible and speaker_label.text == expected_speaker, actor_name + " displays its assigned unique speaker name")
		else:
			_expect(nameplate.visible and speaker_label.text == "Teacher", "Teacher dialogue uses the original role name")
		for dimensions in VIEWPORTS:
			await _resize_window(dimensions)
			var name_rect := nameplate.get_global_rect()
			var panel_rect := panel.get_global_rect()
			_expect(absf(name_rect.position.x - panel_rect.position.x) <= 1.0 and name_rect.end.x <= panel_rect.end.x
				and name_rect.position.y < panel_rect.position.y and name_rect.end.y >= panel_rect.position.y,
				actor_name + " speaker nameplate remains attached to the upper-left frame edge at " + str(dimensions))
			_measure(scene, actor_name, "original-content", expected_width, expected_height)
			await _capture_ui(actor_name + "-" + str(dimensions.x))
		_expect(panel.get_theme_stylebox("panel") == style and label.get_theme_font("font") == font and label.get_theme_font_size("font_size") == 18, actor_name + " original pixel font family and shared readable dialogue size retained")
		if scene_path == OAK:
			var authored_greeting := String(dialogue_source.get("greeting_message")).strip_edges() if dialogue_source != null else ""
			_expect(not authored_greeting.is_empty() and label.text == authored_greeting, actor_name + " exact scene-authored greeting preserved")
			actor.set_physics_process(true)
			var position_before: Vector2 = actor.global_position
			await _physics(10)
			_expect(actor.global_position.is_equal_approx(position_before), actor_name + " dialogue still pauses wandering")
			actor.set_physics_process(false)
			await _tap(scene)
			_expect(not ui.is_dialogue_active() and state.current_task_index == 1 and state.get_mode() == state.GameMode.EXPLORATION, actor_name + " deliberate close preserves quest and resumes exploration")
		else:
			await _tap(scene)
			_expect(ui.get_dialogue_line_index() == 1 and ui.is_dialogue_active() and state.current_task_index == 1, "Teacher one press advances exactly one line without completing early")
			await _tap(scene)
			_expect(not ui.is_dialogue_active() and state.current_task_index == 2, "Teacher existing final deliberate close completes its task once")
		_expect(not panel.visible and _button(scene, "up").is_visible_in_tree() and _button(scene).is_visible_in_tree(), actor_name + " existing control lifecycle restored")
	# Stress wrapping with runtime-only text; no NPC dialogue resource is edited.
	var task_before_long_fixture := int(state.current_task_index)
	for dimensions in VIEWPORTS:
		await _resize_window(dimensions)
		state.push_mode(state.GameMode.DIALOGUE)
		ui.begin_dialogue([LONG_FIXTURE, "Short line."])
		await _frames(5)
		_measure(scene, "long-fixture", "long", expected_width, expected_height, true)
		await _capture_ui(("teacher" if scene_path == TEACHER else "oakleaf") + "-long-" + str(dimensions.x))
		var pages: Array = ui.get("_dialogue_lines")
		var expected_text := LONG_FIXTURE + " Short line."
		_expect(pages.size() > 2 and DIALOGUE_PAGINATOR.normalize_pages(pages) == expected_text,
			"long fixture is paginated and every word survives without reordering or loss")
		var continuation_markers_valid := pages.size() > 1
		for page_index in range(pages.size()):
			var page_text := String(pages[page_index])
			if page_index < pages.size() - 1:
				continuation_markers_valid = continuation_markers_valid and page_text.ends_with("...")
			else:
				continuation_markers_valid = continuation_markers_valid and not page_text.ends_with("...")
		_expect(continuation_markers_valid, "only non-final long-dialogue pages end with a continuation marker")
		_expect(label.text == pages[0] and label.get_line_count() <= 2, "first long-text page stays inside the fixed two-line content area")
		_expect(ui.get_dialogue_line_index() == 0 and label.text == pages[0], "dialogue opens on its first page without the opening interaction skipping it")
		for page_index in range(pages.size()):
			if not ui.is_dialogue_active():
				break
			await _tap(scene)
			if page_index < pages.size() - 1:
				_expect(ui.is_dialogue_active() and ui.get_dialogue_line_index() == page_index + 1
					and label.text == pages[page_index + 1], "ACT advances exactly one continuation page in order")
		_expect(not ui.is_dialogue_active() and state.current_task_index == task_before_long_fixture, "long fixture reaches its final page, then closes without changing the quest")
		state.pop_mode()
		_expect(not panel.visible, "Long fixture final deliberate close still works")

func _verify_pagination_contract(font: Font, font_size: int, available_width: float) -> void:
	var short_source := "A short authored line."
	var short_pages := DIALOGUE_PAGINATOR.paginate_lines([short_source], font, font_size, available_width, 2)
	_expect(short_pages.size() == 1 and short_pages[0] == short_source and not short_pages[0].ends_with("..."),
		"short dialogue remains one unmarked page")
	var long_source := "The village bridge is restored, and every family can safely return home. "
	long_source += "The travelers thank their friends for the patient work and steady courage. "
	long_source += "The celebration begins when the last cart arrives."
	var long_pages := DIALOGUE_PAGINATOR.paginate_lines([long_source], font, font_size, available_width, 2)
	var markers_valid := long_pages.size() > 1
	for page_index in range(long_pages.size()):
		var page_text := long_pages[page_index]
		if page_index < long_pages.size() - 1:
			markers_valid = markers_valid and page_text.ends_with("...")
		else:
			markers_valid = markers_valid and not page_text.ends_with("...")
	_expect(markers_valid, "multi-page dialogue marks every non-final page and leaves the final page unmarked")
	_expect(DIALOGUE_PAGINATOR.normalize_pages(long_pages) == long_source,
		"word-boundary pagination reconstructs every authored character and space in order")
	var authored_ending := "The village is safe..."
	var authored_pages := DIALOGUE_PAGINATOR.paginate_lines([authored_ending], font, font_size, available_width, 2)
	_expect(authored_pages.size() == 1 and authored_pages[0] == authored_ending
		and DIALOGUE_PAGINATOR.normalize_pages(authored_pages) == authored_ending,
		"authored final ellipsis is retained without adding a continuation marker")

func _measure(scene: Node, actor_name: String, stage: String, expected_width: float, expected_height: float, long_text: bool = false) -> void:
	var panel := scene.get_node("CanvasLayer/DialoguePanel") as Control
	var label := panel.get_node("DialogueLabel") as Label
	var rect := panel.get_global_rect()
	var viewport := panel.get_viewport_rect().size
	var inner := label.get_global_rect()
	var prefix := actor_name + " " + stage + " " + str(get_window().size) + ": "
	var geometry := {"scene":scene.scene_file_path, "actor":actor_name, "stage":stage, "window":str(get_window().size), "viewport":str(viewport), "width":rect.size.x, "height":rect.size.y, "rect":str(rect), "label_rect":str(inner), "line_count":label.get_line_count(), "visible_lines":label.get_visible_line_count(), "label_minimum":str(label.get_minimum_size())}
	for property in ["anchor_left", "anchor_top", "anchor_right", "anchor_bottom", "offset_left", "offset_top", "offset_right", "offset_bottom"]:
		geometry[property] = panel.get(property)
	normal_observed.append(geometry)
	print("NORMAL_DIALOGUE_GEOMETRY " + JSON.stringify(geometry))
	_expect(absf(rect.size.x - expected_width) < 1.5, prefix + "shared frame has the reference width")
	_expect(absf(rect.size.y - expected_height) < 1.5, prefix + "frame retains one compact fixed height for short and long dialogue")
	_expect(absf(rect.position.x / viewport.x - 0.055) < 0.01 and absf(rect.end.y / viewport.y - 0.875) < 0.01, prefix + "lower-left reference placement and safe bottom margin")
	_expect(inner.position.x - rect.position.x >= 17.5 and rect.end.x - inner.end.x >= 17.5 and inner.position.y - rect.position.y >= 11.5 and rect.end.y - inner.end.y >= 11.5, prefix + "consistent content padding inside the gold frame")
	_expect(label.get_visible_line_count() == label.get_line_count() and label.size.y + 1.0 >= label.get_minimum_size().y, prefix + "all wrapped lines fit without clipping")
	var act_rect := _button(scene).get_global_rect()
	_expect(not rect.intersects(act_rect) and act_rect.position.x - rect.end.x >= viewport.x * 0.04
		and not _button(scene, "up").is_visible_in_tree(), prefix + "clear of ACT with normal dialogue D-pad lifecycle")

func _silent_maps() -> void:
	for scene_path in [CITY, "res://scenes/2nd Village/Pinehill Village.tscn"]:
		var scene := await _load(scene_path)
		var speakers := 0
		for node in scene.find_children("*", "", true, false):
			if node.has_method("begin_dialogue") or node.has_method("show_dialogue_timed"):
				speakers += 1
		_expect(speakers == 0 and scene.find_children("DialoguePanel", "", true, false).is_empty(), scene_path + " unchanged: no existing shared civilian dialogue component (N/A)")

func _physics(count: int) -> void:
	for frame in count:
		await get_tree().physics_frame

func _capture_ui(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		await get_tree().process_frame
		print("UI_CAPTURE_SKIPPED=headless label=" + label)
		return
	await RenderingServer.frame_post_draw
	var output_path := "user://qa_test_artifacts/normal-dialogue-" + label + ".png"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_path).get_base_dir())
	get_viewport().get_texture().get_image().save_png(output_path)
