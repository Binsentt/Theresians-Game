extends "res://tools/normal_dialogue_size_test.gd"
## Reuses the approved UI checks without overwriting earlier evidence.

const PINEHILL := "res://scenes/2nd Village/Pinehill Village.tscn"
var _evidence_prefix := "user://qa_test_artifacts/final-ui"

func _ready() -> void:
	# Preserve the production autoload contract while hard-disabling transport.
	# The fixture rejects HTTPRequest nodes; empty URL makes HttpApi fail closed
	# before a request node can be created.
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
	var requested_evidence_prefix := OS.get_environment("THERESIANS_QA_CAPTURE_PREFIX").strip_edges()
	if not requested_evidence_prefix.is_empty():
		_evidence_prefix = requested_evidence_prefix if requested_evidence_prefix.begins_with("res://") else "res://" + requested_evidence_prefix.trim_prefix("/")
	get_tree().node_added.connect(func(node: Node) -> void:
		if node is HTTPRequest:
			node.free()
			push_error("UI fixture rejected a live HTTPRequest node")
			get_tree().quit(2)
	)
	_run.call_deferred()

func _run() -> void:
	state = get_node("/root/GameState")
	state.set_script(load("res://tools/preservation_regression_state.gd"))
	state.fixture_path = "user://saves/final_ui_%d.json" % Time.get_ticks_usec()
	inputs = get_node("/root/InputManager")
	interactions = get_node("/root/InteractionManager")
	get_tree().current_scene = null
	if OS.get_environment("THERESIANS_QA_ROLE_ONLY") == "1":
		await _load(OAK)
		var boss_script := load("res://scripts/oakleaf_battle_encounter.gd") as GDScript
		await _role_dialogue_preview("Boss Bandit", boss_script.get_script_constant_map().get("BOSS_CHALLENGE_DIALOGUE", []), "boss-bandit")
		var progression_script := load("res://scripts/progression_battle_encounter.gd") as GDScript
		await _role_dialogue_preview("Wizard", progression_script.get_script_constant_map().get("WIZARD_INTRO_DIALOGUE", []), "wizard")
		print("ROLE_DIALOGUE_ONLY_TEST checks=" + str(checks.size()))
		get_tree().quit(1 if checks.any(func(check: Dictionary) -> bool: return not check.passed) else 0)
		return
	for scene_path in [OAK, TEACHER]:
		await _normal_scene(scene_path)
	await _silent_maps()
	await _world_named_greeting(CITY, "adult-male_npc/Visual", "Elias")
	await _world_named_greeting(PINEHILL, "male-npc/Visual", "Talia")
	await _world_dialogue("Bandit")
	var bandit_scene := get_tree().current_scene
	var bandit_nameplate := bandit_scene.get_node_or_null("CanvasLayer/DialogueNameplate") as PanelContainer if bandit_scene != null else null
	var bandit_speaker_label := bandit_nameplate.get_node_or_null("SpeakerNameLabel") as Label if bandit_nameplate != null else null
	_expect(bandit_nameplate != null and bandit_nameplate.visible and bandit_speaker_label != null and bandit_speaker_label.text == "Bandit",
		"First Bandit encounter uses its role name in the upper-left dialogue nameplate")
	if bandit_nameplate != null and bandit_nameplate.visible:
		await _capture_ui("npc-bandit-named")
	# The inherited map test leaves its final Bandit panel open for inspection.
	# Close it through the real ACT touchscreen path while authorization is
	# disabled in this synthetic fixture, so it cannot launch a battle.
	var bandit_ui := bandit_scene.get_node_or_null("CanvasLayer/Panel") if bandit_scene != null else null
	var saved_playtime_authorized: bool = bool(state.playtime_authorized)
	state.playtime_authorized = false
	if bandit_ui != null and bandit_ui.has_method("is_dialogue_active") and bool(bandit_ui.call("is_dialogue_active")):
		await _tap(bandit_scene)
	await _frames(3)
	var bandit_inactive: bool = bandit_ui != null and not bool(bandit_ui.call("is_dialogue_active"))
	var bandit_mode: int = int(state.get_mode())
	_expect(bandit_inactive and bandit_mode == state.GameMode.EXPLORATION,
		"Bandit dialogue fixture closes before shutdown and restores exploration; inactive=%s mode=%s scene=%s" % [bandit_inactive, bandit_mode, bandit_scene.scene_file_path if bandit_scene != null else "null"])
	state.playtime_authorized = saved_playtime_authorized
	var boss_script := load("res://scripts/oakleaf_battle_encounter.gd") as GDScript
	var boss_lines: Array = boss_script.get_script_constant_map().get("BOSS_CHALLENGE_DIALOGUE", [])
	await _role_dialogue_preview("Boss Bandit", boss_lines, "boss-bandit")
	var progression_script := load("res://scripts/progression_battle_encounter.gd") as GDScript
	var wizard_lines: Array = progression_script.get_script_constant_map().get("WIZARD_INTRO_DIALOGUE", [])
	await _role_dialogue_preview("Wizard", wizard_lines, "wizard")
	for dimensions in VIEWPORTS:
		await _tutorial_layout_at(dimensions)
	await _drain_transient_ui_before_exit()
	var failed := checks.filter(func(check: Dictionary) -> bool: return not check.passed).size()
	var result := {"passed":checks.size() - failed, "failed":failed, "checks":checks,
		"normal":normal_observed, "shared_world":observed, "tutorial":tutorial_observations, "pointer_events":pointer_events,
		"canonical_root":ProjectSettings.globalize_path("res://"), "live_network_calls":0}
	var output := FileAccess.open(_evidence_prefix + "-runtime.json", FileAccess.WRITE)
	output.store_string(JSON.stringify(result, "\t") + "\n")
	output.close()
	print("FINAL_UI_PRESERVATION_TEST " + JSON.stringify({"passed":checks.size() - failed, "failed":failed}))
	get_tree().quit(1 if failed else 0)

func _world_named_greeting(scene_path: String, speaker_path: String, expected_name: String) -> void:
	await _resize_window(Vector2i(1215, 545))
	state.start_new_game(PROFILE, false)
	state.complete_tutorial_activity()
	state.current_task_index = 1
	var scene := await _load(scene_path)
	for body in scene.find_children("*", "CharacterBody2D", true, false):
		body.set_physics_process(false)
	var speaker := scene.get_node_or_null(speaker_path) as Node
	_expect(speaker != null and String(speaker.get("npc_display_name")) == expected_name, scene_path + " assigns the expected unique NPC display name")
	if speaker == null or not speaker.has_method("interact"):
		_expect(false, scene_path + " named civilian remains interactable")
		return
	var greeting := String(speaker.call("_resolved_greeting_message")) if speaker.has_method("_resolved_greeting_message") else String(speaker.get("greeting_message"))
	_expect(not greeting.strip_edges().is_empty(), scene_path + " has its existing authored greeting")
	_expect(bool(speaker.call("interact")), scene_path + " starts the shared greeting interaction")
	await _frames(6)
	var overlay := scene.get_node_or_null("ProgressionDialogueOverlay") as CanvasLayer
	var dialogue_panel := overlay.get_node_or_null("DialoguePanel") as Control if overlay != null else null
	var speaker_label := overlay.get_node_or_null("DialoguePanel/DialogueNameplate/SpeakerNameLabel") as Label if overlay != null else null
	var dialogue_label := overlay.get_node_or_null("DialoguePanel/DialogueLabel") as Label if overlay != null else null
	var expected_pages := DIALOGUE_PAGINATOR.paginate_lines(
		[greeting], dialogue_label.get_theme_font("font"), dialogue_label.get_theme_font_size("font_size"),
		dialogue_panel.size.x - 56.0, 2, expected_name
	) if dialogue_label != null and dialogue_panel != null else []
	_expect(overlay != null and dialogue_panel != null and dialogue_panel.visible, scene_path + " opens the existing fantasy dialogue panel")
	_expect(speaker_label != null and speaker_label.visible and speaker_label.text == expected_name, scene_path + " displays the NPC name in the upper-left nameplate")
	_expect(dialogue_label != null and not expected_pages.is_empty() and dialogue_label.text == expected_pages[0],
		scene_path + " preserves its first bounded greeting page without duplicating the speaker name")
	if dialogue_panel != null and speaker_label != null:
		await _capture_ui("npc-" + ("city" if scene_path == CITY else "pinehill") + "-named")
		var panel_rect := dialogue_panel.get_global_rect()
		var name_rect := speaker_label.get_global_rect()
		_expect(name_rect.position.x >= panel_rect.position.x and name_rect.end.x <= panel_rect.end.x and name_rect.end.y <= panel_rect.end.y,
			scene_path + " nameplate remains inside the dialogue frame")
		var touch := InputEventScreenTouch.new()
		touch.index = 83
		touch.position = dialogue_panel.get_global_rect().get_center()
		touch.pressed = true
		Input.parse_input_event(touch)
		await _frames(2)
		touch.pressed = false
		Input.parse_input_event(touch)
		await _frames(6)
		var panel_closed := not is_instance_valid(dialogue_panel)
		if not panel_closed:
			panel_closed = not dialogue_panel.visible
		_expect(panel_closed and state.get_mode() == state.GameMode.EXPLORATION,
			scene_path + " touch dismissal restores ordinary gameplay")

func _role_dialogue_preview(speaker_name: String, lines: Array, screenshot_name: String) -> void:
	await _resize_window(Vector2i(1215, 545))
	var world := get_tree().current_scene
	var overlay := load("res://ui/progression_dialogue_overlay.tscn").instantiate() as CanvasLayer
	world.add_child(overlay)
	var close_state := {"closed": false}
	overlay.dialogue_closed.connect(func() -> void: close_state.closed = true)
	GameState.push_mode(GameState.GameMode.DIALOGUE)
	overlay.call("show_lines", lines, speaker_name)
	await _frames(4)
	var dialogue_panel := overlay.get_node("DialoguePanel") as Control
	var speaker_label := overlay.get_node("DialoguePanel/DialogueNameplate/SpeakerNameLabel") as Label
	_expect(dialogue_panel.visible and speaker_label.visible and speaker_label.text == speaker_name,
		speaker_name + " uses its existing role-based upper-left nameplate")
	await _capture_ui("npc-" + screenshot_name + "-named")
	for _line_index in range(lines.size()):
		if bool(close_state.closed):
			break
		var touch := InputEventScreenTouch.new()
		touch.index = 93
		touch.position = dialogue_panel.get_global_rect().get_center()
		touch.pressed = true
		# Exercise the exact GUI signal connected by the production overlay.
		# Input.parse_input_event does not reliably route synthetic touch events
		# through a Control's GUI dispatcher in the headless regression runner.
		dialogue_panel.gui_input.emit(touch)
		await _frames(2)
		touch.pressed = false
		dialogue_panel.gui_input.emit(touch)
		await _frames(4)
	_expect(bool(close_state.closed) and not dialogue_panel.visible, speaker_name + " dialogue remains touch-dismissable")
	if GameState.get_mode() == GameState.GameMode.DIALOGUE:
		GameState.pop_mode()
	await _frames(2)
	if is_instance_valid(overlay):
		overlay.queue_free()

func _capture_ui(label: String) -> void:
	# Headless regressions validate geometry and interactions, but a headless
	# DisplayServer does not emit frame_post_draw. Screenshot acceptance is run
	# separately with the graphical renderer.
	if DisplayServer.get_name() == "headless":
		print("SKIP_SCREENSHOT_HEADLESS " + label)
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_evidence_prefix + "-" + label + ".png")

func _drain_transient_ui_before_exit() -> void:
	# This visual suite deliberately triggers quest notifications. Cancel their
	# presentation generation after assertions finish, then let any suspended
	# timer coroutines resume before quitting so the runner reports clean exit.
	var manager := get_node_or_null("/root/QuestNotificationManager")
	if manager != null and manager.has_method("_on_progression_session_reset"):
		manager.call("_on_progression_session_reset", "qa_fixture_cleanup")
	await get_tree().create_timer(3.2).timeout
	await get_tree().process_frame
	var idle := manager == null or (not bool(manager.get("_is_showing")) and int(manager.call("get_pending_notification_count")) == 0)
	_expect(idle, "Transient quest presentation is drained before clean test shutdown")
