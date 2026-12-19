extends SceneTree
## Deterministic battle HUD and timer coverage using real battle scenes and an offline provider.
## No HTTP, account, Save Game, database, or production question calls are made.

const CASES := [
	"male_vs_bandit.tscn",
	"female_vs_bandit.tscn",
	"male_vs_boss.tscn",
	"female_vs_boss_bandit.tscn",
	"male_vs_wizard.tscn",
	"female_vs_wizard1.tscn",
	"male_vs_teacher.tscn",
	"female_vs_teacher.tscn",
]
const BATTLE_DIR := "res://Battle/Battle-Enemy/"
const RESPONSIVE_VIEWPORTS := [
	Vector2i(1280, 720),
	Vector2i(1920, 1080),
	Vector2i(2400, 1080),
	Vector2i(1920, 1200),
	Vector2i(2048, 1536),
	Vector2i(2360, 1640),
	Vector2i(2732, 2048),
]


class OfflineQuestions extends Node:
	signal questions_loaded(count: int)
	var cursor := 0
	var empty_mode := false
	var last_load_error_code := ""
	var last_selection_error_code := ""

	func load_questions() -> void:
		call_deferred("_emit_loaded")

	func _emit_loaded() -> void:
		questions_loaded.emit(0 if empty_mode else 8)

	func get_questions() -> Array[Dictionary]:
		var items: Array[Dictionary] = []
		for index in 8:
			items.append(_question(index))
		return items

	func get_question() -> Dictionary:
		if empty_mode:
			return {}
		var result := _question(cursor)
		cursor = (cursor + 1) % 8
		return result

	func _question(index: int) -> Dictionary:
		return {
			"id": "battle-fixture-%d" % index,
			"question_set_id": 9100,
			"grade": "Grade 1",
			"difficulty": "Easy",
			"question": "Offline fixture %d: 3 + 4 = ?" % index,
			"choices": ["7", "6", "8", "9"],
			"correct": 0,
		}


class OfflineResults extends Node:
	var attempts: Array[Dictionary] = []

	func record_question_attempt(question: Dictionary, correct: bool) -> void:
		attempts.append({"question": question.duplicate(true), "correct": correct})


var _checks: Array[Dictionary] = []
var _provider: OfflineQuestions
var _results: OfflineResults


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	for autoload_name in ["GameState", "QuestionProvider", "HttpApi", "RemoteSync", "MusicManager"]:
		var node := root.get_node_or_null(autoload_name)
		if node != null:
			node.free()
	_provider = OfflineQuestions.new()
	_provider.name = "QuestionProvider"
	root.add_child(_provider)
	_results = OfflineResults.new()
	_results.name = "RemoteSync"
	root.add_child(_results)

	for case_name in CASES:
		var battle := await _create_battle(case_name)
		if battle == null:
			continue
		_check_initial_hud(battle, case_name)
		await _capture_game_viewport(battle, case_name.get_basename() + "_initial_02-00")
		if not OS.get_environment("BATTLE_UI_CAPTURE_DIR").is_empty():
			if case_name == CASES[0]:
				await _capture_responsive_viewports(battle)
			await create_timer(1.2, true).timeout
			await _capture_game_viewport(battle, case_name.get_basename() + "_active_countdown")
		if case_name == CASES[0] and OS.get_environment("BATTLE_UI_CAPTURE_REAL_TIMEOUT") == "1":
			var deadline := Time.get_ticks_msec() + 125000
			while bool(battle.get("_question_active")) and Time.get_ticks_msec() < deadline:
				await process_frame
			_expect(not bool(battle.get("_question_active"))
				and String(battle.get_node("CanvasLayer/QuestionTimerPanel/TimeLabel").text) == "00:00"
				and int(battle.get_node("PlayerHealth").get("health")) == 2
				and int(battle.get_node("EnemyHealth").get("health")) == 3,
				"actual 120-second timeout deducts one player heart and preserves enemy health")
			await _capture_game_viewport(battle, "male_vs_bandit_timeout_00-00")
			await create_timer(0.9, true).timeout
			_expect(bool(battle.get("_question_active"))
				and int(battle.get("_question_seconds_remaining")) == 120,
				"actual timeout advances and resets the next question to 02:00")
			await _capture_game_viewport(battle, "male_vs_bandit_next_question_02-00")
		battle.queue_free()
		await process_frame
		if OS.get_environment("BATTLE_UI_CAPTURE_REAL_TIMEOUT") == "1":
			# The regular local-QA run covers every battle route and all short
			# deterministic timer cases. Keep the real 120-second acceptance run
			# focused so it stays inside the CI job's per-test time budget.
			_finish()
			return

	await _test_answers_and_boundary_race()
	await _test_timeout_damage_reset_pause_and_defeat()
	await _test_unavailable_question_stops_timer()
	_finish()


func _create_battle(case_name: String, duration := 120.0) -> Node:
	var packed := load(BATTLE_DIR + case_name) as PackedScene
	_expect(packed != null, case_name + " loads")
	if packed == null:
		return null
	var battle := packed.instantiate()
	battle.set("question_duration_seconds", duration)
	root.add_child(battle)
	var deadline := Time.get_ticks_msec() + 4000
	while not bool(battle.get("_question_active")) and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect(bool(battle.get("_question_active")), case_name + " presents a valid synthetic question")
	return battle


func _check_initial_hud(battle: Node, case_name: String) -> void:
	var timer := battle.get_node_or_null("CanvasLayer/QuestionTimerPanel") as Control
	var label := battle.get_node_or_null("CanvasLayer/QuestionTimerPanel/TimeLabel") as Label
	var player_actor := battle.get_node_or_null("player") as Sprite2D
	var enemy_actor := battle.get_node_or_null("Bandit") as Sprite2D
	var player_frame := battle.get_node_or_null("PlayerHp") as Sprite2D
	var enemy_frame := battle.get_node_or_null("PlayerHp2") as Sprite2D
	_expect(timer != null and label != null, case_name + " creates its shared timer HUD")
	if label != null:
		_expect(label.text == "02:00", case_name + " starts at 02:00 after a question is available")
	_expect(player_actor != null and enemy_actor != null and player_frame != null and enemy_frame != null,
		case_name + " has both actors and the original HP frames")
	if player_actor == null or enemy_actor == null or player_frame == null or enemy_frame == null:
		return
	_expect(_frame_is_above_actor(player_frame, player_actor), case_name + " Player HP is above the Player sprite")
	_expect(_frame_is_above_actor(enemy_frame, enemy_actor), case_name + " Enemy HP is above the Enemy sprite")
	_expect(absf(player_frame.global_position.x - _visible_sprite_bounds(player_actor).get_center().x) < 1.0,
		case_name + " Player HP is horizontally aligned with the Player")
	_expect(absf(enemy_frame.global_position.x - _visible_sprite_bounds(enemy_actor).get_center().x) < 1.0,
		case_name + " Enemy HP is horizontally aligned with the Enemy")
	if timer != null:
		_expect(not _control_intersects_frame(timer, player_frame) and not _control_intersects_frame(timer, enemy_frame),
			case_name + " timer does not overlap either HP frame")
	var question_panel := battle.get_node_or_null("CanvasLayer/Panel") as Control
	_expect(question_panel != null, case_name + " has its original question panel")
	if question_panel != null:
		_expect(not _control_intersects_frame(question_panel, player_frame)
			and not _control_intersects_frame(question_panel, enemy_frame),
			case_name + " question panel clears both HP frames")
	for answer_button in battle.get_node("CanvasLayer/Panel").get_children():
		if answer_button is Button:
			_expect(not _control_intersects_frame(answer_button, player_frame)
				and not _control_intersects_frame(answer_button, enemy_frame),
				case_name + " answer button clears both HP frames")
	_expect(battle.get_node("CanvasLayer/Panel/ChoiceA").disabled == false,
		case_name + " accepts answers only after the question is available")


func _visible_sprite_bounds(actor: Sprite2D, include_canvas_transform := false) -> Rect2:
	if actor == null or actor.texture == null:
		return Rect2()
	var image := actor.texture.get_image()
	if image == null or image.is_empty():
		return (actor.get_global_transform_with_canvas() if include_canvas_transform else actor.get_global_transform()) * actor.get_rect()
	var source_region: Rect2i
	if actor.region_enabled:
		source_region = Rect2i(actor.region_rect.position, actor.region_rect.size)
	else:
		var cell_size := Vector2i(int(actor.texture.get_width() / actor.hframes), int(actor.texture.get_height() / actor.vframes))
		source_region = Rect2i(actor.get_frame_coords() * cell_size, cell_size)
	var cell_image := image.get_region(source_region)
	var min_x := cell_image.get_width()
	var min_y := cell_image.get_height()
	var max_x := -1
	var max_y := -1
	for y in range(cell_image.get_height()):
		for x in range(cell_image.get_width()):
			if cell_image.get_pixel(x, y).a >= 0.25:
				min_x = mini(min_x, x)
				min_y = mini(min_y, y)
				max_x = maxi(max_x, x)
				max_y = maxi(max_y, y)
	if max_x < min_x or max_y < min_y:
		return (actor.get_global_transform_with_canvas() if include_canvas_transform else actor.get_global_transform()) * actor.get_rect()
	var sprite_rect := actor.get_rect()
	var region_size := Vector2(source_region.size)
	var local_rect := Rect2(
		sprite_rect.position + Vector2(min_x, min_y) * sprite_rect.size / region_size,
		Vector2(max_x - min_x + 1, max_y - min_y + 1) * sprite_rect.size / region_size
	)
	if actor.flip_h:
		local_rect.position.x = sprite_rect.position.x + (1.0 - float(max_x + 1) / region_size.x) * sprite_rect.size.x
	if actor.flip_v:
		local_rect.position.y = sprite_rect.position.y + (1.0 - float(max_y + 1) / region_size.y) * sprite_rect.size.y
	var sprite_transform := actor.get_global_transform_with_canvas() if include_canvas_transform else actor.get_global_transform()
	return sprite_transform * local_rect

func _frame_is_above_actor(frame: Sprite2D, actor: Sprite2D) -> bool:
	var frame_bounds: Rect2 = frame.get_global_transform() * frame.get_rect()
	var actor_bounds := _visible_sprite_bounds(actor)
	var vertical_gap := actor_bounds.position.y - frame_bounds.end.y
	return vertical_gap >= 7.0 and vertical_gap <= 9.0


func _control_intersects_frame(control: Control, frame: Sprite2D) -> bool:
	var control_rect := control.get_global_rect()
	var size := frame.get_rect().size * frame.global_scale.abs()
	var frame_rect := Rect2(frame.global_position - size * 0.5, size)
	return control_rect.intersects(frame_rect)


func _capture_game_viewport(battle: Node, capture_name: String) -> void:
	var output_directory := OS.get_environment("BATTLE_UI_CAPTURE_DIR")
	if output_directory.is_empty() or not is_instance_valid(battle):
		return
	await RenderingServer.frame_post_draw
	var image := battle.get_viewport().get_texture().get_image()
	var output_path := output_directory.path_join(capture_name + ".png")
	var save_error := image.save_png(output_path)
	_expect(save_error == OK, "runtime screenshot saved: " + output_path)


func _capture_responsive_viewports(battle: Node) -> void:
	for viewport_size in RESPONSIVE_VIEWPORTS:
		DisplayServer.window_set_size(viewport_size)
		await process_frame
		await process_frame
		_check_responsive_geometry(battle, viewport_size)
		await _capture_game_viewport(battle, "male_vs_bandit_" + str(viewport_size.x) + "x" + str(viewport_size.y))
	DisplayServer.window_set_size(Vector2i(1215, 545))
	await process_frame
	await process_frame


func _check_responsive_geometry(battle: Node, viewport_size: Vector2i) -> void:
	var timer := battle.get_node("CanvasLayer/QuestionTimerPanel") as Control
	var timer_rect: Rect2 = timer.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, timer.size)
	var question_panel := battle.get_node("CanvasLayer/Panel") as Control
	var question_panel_rect: Rect2 = question_panel.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, question_panel.size)
	var viewport_rect := Rect2(Vector2.ZERO, Vector2(viewport_size))
	_expect(viewport_rect.encloses(timer_rect), "%s timer remains inside the viewport" % str(viewport_size))
	_expect(viewport_rect.encloses(question_panel_rect), "%s question panel remains inside the viewport" % str(viewport_size))
	for role in [{"actor": "player", "frame": "PlayerHp"}, {"actor": "Bandit", "frame": "PlayerHp2"}]:
		var actor := battle.get_node(String(role.actor)) as Sprite2D
		var frame := battle.get_node(String(role.frame)) as Sprite2D
		var actor_rect: Rect2 = _visible_sprite_bounds(actor, true)
		var frame_rect: Rect2 = frame.get_global_transform_with_canvas() * frame.get_rect()
		_expect(viewport_rect.encloses(frame_rect), "%s %s frame remains on-screen" % [str(viewport_size), String(role.frame)])
		_expect(frame_rect.end.y <= actor_rect.position.y,
			"%s %s stays above its actor" % [str(viewport_size), String(role.frame)])
		_expect(not timer_rect.intersects(frame_rect), "%s timer and %s frame do not overlap" % [str(viewport_size), String(role.frame)])
		_expect(not question_panel_rect.intersects(frame_rect),
			"%s question panel and %s frame do not overlap" % [str(viewport_size), String(role.frame)])
		for answer_name in ["ChoiceA", "ChoiceB", "ChoiceC", "ChoiceD"]:
			var answer_button := battle.get_node("CanvasLayer/Panel/" + answer_name) as Control
			var answer_rect: Rect2 = answer_button.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, answer_button.size)
			_expect(viewport_rect.encloses(answer_rect), "%s %s remains inside the viewport" % [str(viewport_size), answer_name])
			_expect(not answer_rect.intersects(frame_rect),
				"%s %s and %s frame do not overlap" % [str(viewport_size), answer_name, String(role.frame)])


func _test_answers_and_boundary_race() -> void:
	var battle := await _create_battle("male_vs_bandit.tscn")
	if battle == null:
		return
	var initial_attempts := _results.attempts.size()
	var authored_player_hp_position: Vector2 = battle.get_node("PlayerHp").position
	var authored_enemy_hp_position: Vector2 = battle.get_node("PlayerHp2").position
	var question_epoch := int(battle.get("_question_epoch"))
	battle.call("answer_selected", 0)
	_expect(int(battle.get_node("EnemyHealth").get("health")) == 2,
		"correct answer removes one enemy heart")
	_expect(int(battle.get_node("PlayerHealth").get("health")) == 3,
		"correct answer preserves player health")
	_expect(String(battle.get_node("CanvasLayer/QuestionTimerPanel/TimeLabel").text) == "02:00"
		and int(battle.get("_question_seconds_remaining")) == 120,
		"next question resets its timer to 02:00")
	var seconds_before_late_tick := int(battle.get("_question_seconds_remaining"))
	battle.call("_on_question_timer_tick", question_epoch)
	_expect(int(battle.get("_question_seconds_remaining")) == seconds_before_late_tick,
		"late timer tick from answered question cannot affect the next question")
	battle.call("answer_selected", 1)
	_expect(int(battle.get_node("PlayerHealth").get("health")) == 2,
		"incorrect answer removes one player heart")
	_expect(int(battle.get_node("EnemyHealth").get("health")) == 2,
		"incorrect answer preserves enemy health")
	_expect(_results.attempts.size() == initial_attempts + 2
		and bool(_results.attempts[initial_attempts].correct)
		and not bool(_results.attempts[initial_attempts + 1].correct),
		"correct and incorrect answers are each recorded once")
	_expect(battle.get_node("PlayerHp").position == authored_player_hp_position and battle.get_node("PlayerHp2").position == authored_enemy_hp_position,
		"answer transitions preserve authored HP frame positions")
	battle.queue_free()
	await process_frame


func _test_timeout_damage_reset_pause_and_defeat() -> void:
	var battle := await _create_battle("female_vs_bandit.tscn", 2.0)
	if battle == null:
		return
	var initial_attempts := _results.attempts.size()
	var authored_player_hp_position: Vector2 = battle.get_node("PlayerHp").position
	var authored_enemy_hp_position: Vector2 = battle.get_node("PlayerHp2").position
	var timer := battle.get_node("QuestionCountdown") as Timer
	_expect(int(battle.get("_question_seconds_remaining")) == 2
		and String(battle.get_node("CanvasLayer/QuestionTimerPanel/TimeLabel").text) == "00:02",
		"short deterministic test starts from its configured duration")
	await create_timer(1.2, true).timeout
	_expect(int(battle.get("_question_seconds_remaining")) == 1
		and String(battle.get_node("CanvasLayer/QuestionTimerPanel/TimeLabel").text) == "00:01",
		"real timer tick updates the countdown by one second")
	paused = true
	var paused_seconds := int(battle.get("_question_seconds_remaining"))
	await create_timer(1.2, true).timeout
	_expect(int(battle.get("_question_seconds_remaining")) == paused_seconds,
		"battle timer does not count down while the scene tree is paused")
	paused = false
	var epoch := int(battle.get("_question_epoch"))
	battle.call("_on_question_timer_tick", epoch)
	battle.call("_on_question_timer_tick", epoch)
	_expect(int(battle.get_node("PlayerHealth").get("health")) == 2,
		"timeout deducts exactly one player heart even if a duplicate callback is delivered")
	_expect(int(battle.get_node("EnemyHealth").get("health")) == 3,
		"timeout never deducts enemy health")
	_expect(String(battle.get_node("CanvasLayer/QuestionTimerPanel/TimeLabel").text) == "00:00",
		"timeout displays its result before advancing")
	_expect(_results.attempts.size() == initial_attempts + 1 and not bool(_results.attempts.back().correct),
		"timeout is recorded once as an unanswered incorrect result")
	await create_timer(0.9, true).timeout
	_expect(int(battle.get_node("PlayerHealth").get("health")) == 2
		and int(battle.get_node("EnemyHealth").get("health")) == 3,
		"next question follows timeout without additional damage")
	_expect(bool(battle.get("_question_active"))
		and int(battle.get("_question_seconds_remaining")) == 2
		and String(battle.get_node("CanvasLayer/QuestionTimerPanel/TimeLabel").text) == "00:02",
		"test duration resets on the next question")
	_expect(battle.get_node("PlayerHp").position == authored_player_hp_position and battle.get_node("PlayerHp2").position == authored_enemy_hp_position,
		"timeout and next-question transitions preserve authored HP frame positions")
	for timeout_index in 2:
		epoch = int(battle.get("_question_epoch"))
		battle.call("_on_question_timer_tick", epoch)
		battle.call("_on_question_timer_tick", epoch)
		await create_timer(0.9, true).timeout
	_expect(int(battle.get_node("PlayerHealth").get("health")) == 0,
		"consecutive timeouts reach defeat at zero health without negative health")
	_expect(bool(battle.get("_battle_finished_emitted")) and not bool(battle.get("_question_active"))
		and timer.is_stopped(),
		"defeat ends the battle exactly once and the timer is stopped")
	battle.queue_free()
	paused = false
	await process_frame


func _test_unavailable_question_stops_timer() -> void:
	_provider.empty_mode = true
	var packed := load(BATTLE_DIR + "male_vs_teacher.tscn") as PackedScene
	if packed == null:
		_expect(false, "missing-question fixture scene loads")
		return
	var battle := packed.instantiate()
	root.add_child(battle)
	await process_frame
	await process_frame
	_expect(not bool(battle.get("_question_active"))
		and (battle.get_node("QuestionCountdown") as Timer).is_stopped()
		and String(battle.get_node("CanvasLayer/QuestionTimerPanel/TimeLabel").text) == "--:--",
		"unavailable-question state keeps timer stopped")
	battle.queue_free()
	await process_frame
	_provider.empty_mode = false


func _expect(passed: bool, description: String) -> void:
	_checks.append({"passed": passed, "description": description})
	if not passed:
		printerr("FAIL: " + description)


func _finish() -> void:
	var failures := 0
	for item in _checks:
		if not bool(item.passed):
			failures += 1
	print("BATTLE_TIMER_UI_TEST " + JSON.stringify({
		"passed": _checks.size() - failures,
		"failed": failures,
		"scenes": CASES.size(),
		"live_http_calls": 0,
		"production_save_calls": 0,
	}))
	quit(0 if failures == 0 else 1)
