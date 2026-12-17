extends Node
## Renders a routed battle with the real in-game HUD/Settings scene layered as in
## OakleafBattleEncounter. Transport is synthetic and no save/network writes run.

const BATTLE_SCENE := "res://Battle/Battle-Enemy/male_vs_bandit.tscn"
const HUD_SCENE := "res://ui/game_hud.tscn"


class OfflineQuestionProvider extends Node:
	signal questions_loaded(count: int)

	func load_questions() -> void:
		questions_loaded.emit(1)

	func get_questions() -> Array[Dictionary]:
		return [_question()]

	func get_question() -> Dictionary:
		return _question()

	func _question() -> Dictionary:
		return {
			"id": "offline-overlay-fixture",
			"question_set_id": 9101,
			"grade": "Grade 1",
			"difficulty": "Easy",
			"question": "Offline overlay fixture: 3 + 4 = ?",
			"choices": ["7", "6", "8", "9"],
			"correct": 0,
		}


class OfflineResults extends Node:
	var attempts: Array[Dictionary] = []

	func record_question_attempt(question: Dictionary, correct: bool) -> void:
		attempts.append({"question": question.duplicate(true), "correct": correct})


var _checks: Array[Dictionary] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	for autoload_name in ["HttpApi", "RemoteSync", "QuestionProvider", "MusicManager"]:
		var live_node := get_tree().root.get_node_or_null(autoload_name)
		if live_node != null:
			live_node.free()
	var game_state := get_tree().root.get_node_or_null("GameState")
	_expect(game_state != null, "isolated GameState autoload is available")
	if game_state == null:
		_finish()
		return
	game_state.set("current_lives", 3)
	game_state.set("max_lives", 3)
	game_state.set("current_task_index", -1)
	game_state.set("current_quest", "Synthetic battle objective")
	game_state.set("journey_complete", false)
	game_state.set("battle_active", true)
	print("OVERLAY_STAGE=STATE_READY")

	var world_wrapper := Node2D.new()
	world_wrapper.name = "SyntheticWorldWrapper"
	get_tree().root.add_child(world_wrapper)
	var hud_packed := load(HUD_SCENE) as PackedScene
	_expect(hud_packed != null, "real gameplay HUD scene loads")
	if hud_packed == null:
		_finish()
		return
	var hud := hud_packed.instantiate() as CanvasLayer
	hud.name = "GameHUD"
	world_wrapper.add_child(hud)
	print("OVERLAY_STAGE=HUD_ADDED")

	var provider := OfflineQuestionProvider.new()
	provider.name = "QuestionProvider"
	get_tree().root.add_child(provider)
	var results := OfflineResults.new()
	results.name = "RemoteSync"
	get_tree().root.add_child(results)

	var presentation_layer := CanvasLayer.new()
	presentation_layer.name = "OriginalBattlePresentation"
	presentation_layer.layer = -1
	world_wrapper.add_child(presentation_layer)
	var battle_packed := load(BATTLE_SCENE) as PackedScene
	_expect(battle_packed != null, "real routed Bandit battle scene loads")
	if battle_packed == null:
		_finish()
		return
	var battle := battle_packed.instantiate()
	var question_canvas := battle.get_node_or_null("CanvasLayer") as CanvasLayer
	if question_canvas != null:
		question_canvas.layer = 0
	presentation_layer.add_child(battle)
	print("OVERLAY_STAGE=BATTLE_ADDED")

	# Match the actual presentation path: the map root is hidden while its
	# independent HUD CanvasLayer and the battle overlays remain installed.
	world_wrapper.hide()
	print("OVERLAY_STAGE=WAIT_QUESTION")
	var deadline := Time.get_ticks_msec() + 8000
	while not _question_is_visibly_ready(battle) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var question_ready := _question_is_visibly_ready(battle)
	print("OVERLAY_STAGE=QUESTION_STATE ready=" + str(question_ready)
		+ " active=" + str(bool(battle.get("_question_active")))
		+ " text=" + str((battle.get_node_or_null("CanvasLayer/Panel/QuestionLabel") as Label).text if battle.get_node_or_null("CanvasLayer/Panel/QuestionLabel") is Label else "missing"))
	_expect(question_ready, "valid offline question and all four choices become visibly ready")
	if not question_ready:
		_finish()
		return
	await get_tree().process_frame
	var rendered_frame := false
	if DisplayServer.get_name() == "headless":
		# CI validates the live scene and layout state, but the headless driver
		# cannot emit frame_post_draw or produce a meaningful screenshot.
		print("OVERLAY_RENDER_CAPTURE=SKIPPED headless runtime state verified")
	else:
		rendered_frame = await _wait_for_rendered_frame()
		_expect(rendered_frame, "graphical runtime renderer completes a frame after the battle question is ready")
	print("OVERLAY_STAGE=QUESTION_READY rendered=" + str(rendered_frame))

	var timer := battle.get_node_or_null("CanvasLayer/QuestionTimerPanel") as Control
	var time_panel := hud.get_node_or_null("TimeMargin/TimePanel") as Control
	var quest_panel := hud.get_node_or_null("QuestGuide") as Control
	var settings_button := hud.get_node_or_null("Settings-Ingame/Settings-Logo-Button") as Control
	var experience_panel := hud.get("_experience_panel") as Control
	var player_frame := battle.get_node_or_null("PlayerHp") as Sprite2D
	var enemy_frame := battle.get_node_or_null("PlayerHp2") as Sprite2D
	var question_panel := battle.get_node_or_null("CanvasLayer/Panel") as Control
	_expect(bool(battle.get("_question_active")), "valid offline question is active")
	_expect(timer != null and time_panel != null and quest_panel != null and settings_button != null,
		"timer, playtime, current quest, and Settings controls exist")
	_expect(experience_panel != null, "existing Level/EXP panel remains present")
	if timer != null and time_panel != null:
		_expect(not _rect(timer).intersects(_rect(time_panel)), "question timer clears the playtime panel")
	if timer != null and quest_panel != null:
		_expect(not _rect(timer).intersects(_rect(quest_panel)), "question timer clears the Current Quest panel")
	if timer != null and settings_button != null:
		_expect(not _rect(timer).intersects(_rect(settings_button)), "question timer clears the Settings button")
	if quest_panel != null:
		_expect(quest_panel.is_visible_in_tree(), "Current Quest remains visible during the battle presentation")
	if settings_button != null:
		_expect(settings_button.is_visible_in_tree(), "Settings remains accessible during the battle presentation")
	if question_panel != null and quest_panel != null:
		_expect(not _rect(question_panel).intersects(_rect(quest_panel)), "question panel clears the Current Quest panel")
	if settings_button != null and enemy_frame != null:
		_expect(not _rect(settings_button).intersects(_sprite_rect(enemy_frame)), "Settings clears Enemy HP")
	if timer != null and player_frame != null and enemy_frame != null:
		_expect(not _rect(timer).intersects(_sprite_rect(player_frame))
			and not _rect(timer).intersects(_sprite_rect(enemy_frame)), "timer clears both battle HP frames")

	var capture_path := OS.get_environment("BATTLE_HUD_OVERLAY_CAPTURE")
	if not capture_path.is_empty():
		var viewport_image := get_viewport().get_texture().get_image()
		if rendered_frame:
			_expect(viewport_image.save_png(capture_path) == OK, "combined HUD/battle runtime screenshot saved")
	world_wrapper.queue_free()
	provider.queue_free()
	results.queue_free()
	await get_tree().process_frame
	_finish()


func _question_is_visibly_ready(battle: Node) -> bool:
	var question_label := battle.get_node_or_null("CanvasLayer/Panel/QuestionLabel") as Label
	var timer_label := battle.get_node_or_null("CanvasLayer/QuestionTimerPanel/TimeLabel") as Label
	if question_label == null or timer_label == null or timer_label.text != "02:00":
		return false
	for choice_name in ["ChoiceA", "ChoiceB", "ChoiceC", "ChoiceD"]:
		var choice := battle.get_node_or_null("CanvasLayer/Panel/" + choice_name) as Button
		if choice == null or choice.disabled or choice.text.is_empty():
			return false
	return true


func _wait_for_rendered_frame(timeout_ms: int = 3000) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	var rendered := [false]
	var callback := func() -> void:
		rendered[0] = true
	RenderingServer.frame_post_draw.connect(callback, CONNECT_ONE_SHOT)
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not rendered[0] and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not rendered[0] and RenderingServer.frame_post_draw.is_connected(callback):
		RenderingServer.frame_post_draw.disconnect(callback)
	return bool(rendered[0])


func _rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)


func _sprite_rect(sprite: Sprite2D) -> Rect2:
	return sprite.get_global_transform_with_canvas() * sprite.get_rect()


func _expect(passed: bool, description: String) -> void:
	_checks.append({"passed": passed, "description": description})
	if not passed:
		printerr("FAIL: " + description)


func _finish() -> void:
	var failures := 0
	for item in _checks:
		if not bool(item.passed):
			failures += 1
	print("BATTLE_HUD_OVERLAY_TEST " + JSON.stringify({
		"passed": _checks.size() - failures,
		"failed": failures,
		"live_http_calls": 0,
		"production_save_calls": 0,
	}))
	get_tree().quit(0 if failures == 0 else 1)
