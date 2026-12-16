extends Node2D

const QuestionProviderScript = preload("res://scripts/question_provider.gd")

const DEFAULT_QUESTION_DURATION_SECONDS := 120.0
const QUESTION_TIMEOUT_FEEDBACK_SECONDS := 0.7
const HEALTH_ROW_WIDTH := 86.0
const HEALTH_ROW_HEIGHT := 24.0
const HEALTH_FRAME_GAP := 8.0
const HUD_EDGE_PADDING := 14.0
const TIMER_LEFT := 190.0
const TIMER_TOP := 12.0
const QUESTION_PANEL_LEFT_ANCHOR := 0.325
const QUESTION_PANEL_RIGHT_ANCHOR := 0.675
const QUESTION_CHOICE_HORIZONTAL_INSET_RATIO := 0.035
const TIMER_FONT_PATH := "res://Font/PressStart2P.ttf"
const TIMER_GOLD := Color("#f2d273")

signal battle_finished(success: bool)

# Character Nodes
@onready var player_character = $player
@onready var enemy_character = $Bandit

# Slash Effects
@onready var player_effect = $player/SlashEffect
@onready var enemy_effect = $Bandit/SlashEffect

# Health Systems
@onready var player = $PlayerHealth
@onready var enemy = $EnemyHealth

# UI
@onready var question_label = $CanvasLayer/Panel/QuestionLabel

@onready var buttons = [
	$CanvasLayer/Panel/ChoiceA,
	$CanvasLayer/Panel/ChoiceB,
	$CanvasLayer/Panel/ChoiceC,
	$CanvasLayer/Panel/ChoiceD
]

var current_question := 0
var questions: Array[Dictionary] = []
var _provider: Node = null
var _current_question_data: Dictionary = {}
var _provider_load_completed := false
var _battle_finished_emitted := false
var _network_retry_available := false
var _network_retry_in_progress := false
var _current_question_presented_at := ""
var _current_question_presented_unix := -1.0
var _current_question_experience_event_id := ""
var _music_return_scene_path := ""
@export_range(1.0, 600.0, 1.0) var question_duration_seconds := DEFAULT_QUESTION_DURATION_SECONDS
var _question_timer: Timer
var _question_timer_label: Label
var _question_timer_callback := Callable()
var _question_epoch := 0
var _question_active := false
var _question_seconds_remaining := 0
var _visible_bounds_cache: Dictionary = {}

func _ready():
	_create_question_timer_hud()
	_position_battle_health_indicators()
	_fit_question_panel_between_health_indicators()
	_music_return_scene_path = _resolve_music_return_scene_path()
	var music_manager := get_node_or_null("/root/MusicManager")
	if music_manager != null and music_manager.has_method("play_for_scene"):
		music_manager.call("play_for_scene", scene_file_path)
	question_label.text = "Loading questions..."
	for button in buttons:
		button.text = ""
	disable_buttons()
	_provider = get_node_or_null("/root/QuestionProvider")
	if _provider == null:
		_provider = QuestionProviderScript.new()
		_provider.name = "QuestionProvider"
		get_tree().root.add_child(_provider)

	# Load questions from provider if available, otherwise empty
	if _provider != null and _provider.has_method("load_questions"):
		_provider_load_completed = false
		var connected := false
		if _provider.has_signal("questions_loaded"):
			connected = _provider.connect("questions_loaded", Callable(self, "_on_questions_loaded"), CONNECT_ONE_SHOT) == OK
		_provider.call("load_questions")
		if connected:
			while not _provider_load_completed:
				await get_tree().process_frame
		var loaded = _provider.call("get_questions") if _provider.has_method("get_questions") else []
		if loaded is Array:
			questions = Array(loaded)
		else:
			questions = []
	else:
		questions = []

	if questions.is_empty():
		_show_question_load_failure()
		return

	# Initialize the first question
	load_question()


func _exit_tree() -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == self:
		return
	var music_manager := tree.root.get_node_or_null("MusicManager")
	if music_manager != null and music_manager.has_method("play_for_scene") and not _music_return_scene_path.is_empty():
		music_manager.call("play_for_scene", _music_return_scene_path)


func _resolve_music_return_scene_path() -> String:
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null:
		var context: Variant = game_state.get("encounter_context")
		if context is Dictionary:
			var source_scene_path := String(context.get("source_scene_path", "")).strip_edges()
			if not source_scene_path.is_empty():
				return source_scene_path
	var tree := get_tree()
	if tree != null and tree.current_scene != null:
		return tree.current_scene.scene_file_path
	return ""


func _on_questions_loaded(_count: int) -> void:
	_provider_load_completed = true


func load_question():
	_stop_question_timer()
	disable_buttons()
	if _network_retry_available or _network_retry_in_progress:
		return
	if _provider != null and _provider.has_method("get_question"):
		var provider_question: Dictionary = _provider.call("get_question")
		if provider_question.is_empty():
			_show_question_load_failure()
			return
		_set_presented_question(provider_question)
		question_label.text = String(provider_question.get("question", ""))
		var provider_choices: Array = provider_question.get("choices", ["", "", "", ""])
		for i in range(buttons.size()):
			buttons[i].text = String(provider_choices[i] if i < provider_choices.size() else "")
		enable_buttons()
		return

	current_question += 1
	if current_question >= questions.size():
		current_question = 0
		questions.shuffle()

	var q: Dictionary = questions[current_question]
	_set_presented_question(q)
	question_label.text = String(q.get("question", ""))
	var choices: Array = q.get("choices", ["", "", "", ""])
	for i in range(buttons.size()):
		buttons[i].text = String(choices[i] if i < choices.size() else "")
	enable_buttons()


func answer_selected(index:int):
	if _battle_finished_emitted or not _question_active or _network_retry_available or _network_retry_in_progress:
		return
	_question_active = false
	_stop_question_timer()
	disable_buttons()
	var q: Dictionary = _current_question_data.duplicate(true)
	if q.is_empty() and current_question < questions.size():
		q = questions[current_question]
	if q is Dictionary:
		var answer_submitted_unix := Time.get_unix_time_from_system()
		q["question_presented_at"] = _current_question_presented_at
		q["answer_submitted_at"] = Time.get_datetime_string_from_system(true) + "Z"
		if _current_question_presented_unix >= 0.0:
			q["response_time_seconds"] = maxi(0, int(answer_submitted_unix - _current_question_presented_unix))
		var is_correct := index == int(q.get("correct", -1))
		_record_question_attempt(q, is_correct)
		if is_correct:
			print("Correct!")
			enemy_effect.play_effect()
			enemy.take_damage()
		else:
			print("Wrong!")
			player_effect.play_effect()
			player.take_damage()

	if enemy.health <= 0:
		question_label.text = "YOU WIN!"
		_finish_battle(true)
		return

	if player.health <= 0:
		question_label.text = "GAME OVER!"
		_finish_battle(false)
		return

	load_question()


func _set_presented_question(question: Dictionary) -> void:
	_current_question_data = question.duplicate(true)
	_current_question_presented_unix = Time.get_unix_time_from_system()
	_current_question_presented_at = Time.get_datetime_string_from_system(true) + "Z"
	_current_question_experience_event_id = ""
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null and game_state.has_method("next_experience_answer_event_id"):
		_current_question_experience_event_id = String(game_state.call("next_experience_answer_event_id"))


func _record_question_attempt(question: Dictionary, is_correct: bool) -> void:
	# Keep battle damage and progression untouched; this only projects the result into Save Game analytics.
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null:
		game_state.total_questions += 1
		if is_correct:
			game_state.correct_answers += 1
		else:
			game_state.incorrect_answers += 1
		var question_difficulty := String(question.get("difficulty", game_state.difficulty_level)).strip_edges()
		if not question_difficulty.is_empty():
			game_state.difficulty_level = question_difficulty
		if game_state.has_method("record_question_attempt"):
			game_state.call("record_question_attempt", question.duplicate(true), is_correct)
		if game_state.has_method("record_quiz_answer_experience"):
			game_state.call("record_quiz_answer_experience", is_correct, _current_question_experience_event_id)

	var remote_sync := get_node_or_null("/root/RemoteSync")
	if remote_sync != null and remote_sync.has_method("record_question_attempt"):
		# RemoteSync durably appends the answer before its first await. Invoke it
		# immediately so a scene change or crash cannot cancel the enqueue.
		remote_sync.call("record_question_attempt", question.duplicate(true), is_correct)


func disable_buttons():
	for button in buttons:
		button.disabled = true


func enable_buttons() -> void:
	if _battle_finished_emitted or _current_question_data.is_empty():
		return
	_question_active = true
	_question_epoch += 1
	if not _question_timer_callback.is_null() and _question_timer.timeout.is_connected(_question_timer_callback):
		_question_timer.timeout.disconnect(_question_timer_callback)
	_question_timer_callback = Callable(self, "_on_question_timer_tick").bind(_question_epoch)
	_question_timer.timeout.connect(_question_timer_callback)
	_question_seconds_remaining = maxi(1, int(ceil(question_duration_seconds)))
	_update_question_timer_label()
	_question_timer.start(1.0)
	for button in buttons:
		button.disabled = false


func _create_question_timer_hud() -> void:
	var canvas := get_node_or_null("CanvasLayer") as CanvasLayer
	if canvas == null:
		push_error("Battle scene is missing its CanvasLayer; the question timer cannot be displayed.")
		return
	_question_timer = Timer.new()
	_question_timer.name = "QuestionCountdown"
	_question_timer.one_shot = false
	_question_timer.wait_time = 1.0
	_question_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_question_timer)

	var timer_panel := PanelContainer.new()
	timer_panel.name = "QuestionTimerPanel"
	timer_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	timer_panel.position = Vector2(TIMER_LEFT, TIMER_TOP)
	timer_panel.size = Vector2(148.0, 44.0)
	timer_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.043, 0.063, 0.141, 0.94)
	panel_style.border_color = Color(0.949, 0.824, 0.443, 1.0)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(6)
	timer_panel.add_theme_stylebox_override("panel", panel_style)
	var timer_label := Label.new()
	timer_label.name = "TimeLabel"
	timer_label.text = "--:--"
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	timer_label.add_theme_color_override("font_color", TIMER_GOLD)
	timer_label.add_theme_color_override("font_outline_color", Color.BLACK)
	timer_label.add_theme_constant_override("outline_size", 3)
	timer_label.add_theme_font_size_override("font_size", 16)
	var timer_font := load(TIMER_FONT_PATH) as Font
	if timer_font != null:
		timer_label.add_theme_font_override("font", timer_font)
	timer_panel.add_child(timer_label)
	canvas.add_child(timer_panel)
	_question_timer_label = timer_label


func _on_question_timer_tick(epoch: int) -> void:
	if epoch != _question_epoch or not _question_active or _battle_finished_emitted:
		_question_timer.stop()
		return
	_question_seconds_remaining = maxi(0, _question_seconds_remaining - 1)
	_update_question_timer_label()
	if _question_seconds_remaining == 0:
		_resolve_question_timeout()


func _resolve_question_timeout() -> void:
	if not _question_active or _battle_finished_emitted:
		return
	_question_active = false
	_question_epoch += 1
	_question_timer.stop()
	disable_buttons()
	_question_timer_label.text = "00:00"
	_question_timer_label.add_theme_color_override("font_color", Color("#ff7373"))
	var timed_out_question := _current_question_data.duplicate(true)
	if not timed_out_question.is_empty():
		var now_unix := Time.get_unix_time_from_system()
		timed_out_question["question_presented_at"] = _current_question_presented_at
		timed_out_question["answer_submitted_at"] = Time.get_datetime_string_from_system(true) + "Z"
		timed_out_question["response_time_seconds"] = maxi(0, int(now_unix - _current_question_presented_unix))
		_record_question_attempt(timed_out_question, false)
	player_effect.play_effect()
	player.take_damage()
	if player.health <= 0:
		question_label.text = "GAME OVER!"
		_finish_battle(false)
		return
	question_label.text = "TIME'S UP!"
	_advance_after_timeout()


func _advance_after_timeout() -> void:
	# The short result hold lets the player see the timeout and updated heart before
	# the next valid question starts. process_always=false preserves pause behavior.
	await get_tree().create_timer(QUESTION_TIMEOUT_FEEDBACK_SECONDS, false).timeout
	if not is_inside_tree() or _battle_finished_emitted:
		return
	_question_timer_label.add_theme_color_override("font_color", TIMER_GOLD)
	load_question()


func _update_question_timer_label() -> void:
	if _question_timer_label == null:
		return
	var minutes := int(_question_seconds_remaining / 60)
	var seconds := _question_seconds_remaining % 60
	_question_timer_label.text = "%02d:%02d" % [minutes, seconds]


func _stop_question_timer() -> void:
	_question_active = false
	_question_epoch += 1
	if _question_timer != null:
		_question_timer.stop()


func _position_battle_health_indicators() -> void:
	var player_frame := get_node_or_null("PlayerHp") as Sprite2D
	var enemy_frame := get_node_or_null("PlayerHp2") as Sprite2D
	if player_frame == null or enemy_frame == null or player_frame.texture == null:
		return
	var actor_top := minf(_visible_sprite_top(player_character), _visible_sprite_top(enemy_character))
	var frame_height := player_frame.get_rect().size.y * absf(player_frame.global_scale.y)
	var center_y := maxf(frame_height * 0.5 + HUD_EDGE_PADDING, actor_top - HEALTH_FRAME_GAP - frame_height * 0.5)
	_position_health_indicator(player_character, player_frame, player, center_y)
	_position_health_indicator(enemy_character, enemy_frame, enemy, center_y)


func _fit_question_panel_between_health_indicators() -> void:
	# Keep the original question panel and answer style while clearing the newly
	# actor-aligned HP frames on both sides.
	var panel := get_node_or_null("CanvasLayer/Panel") as Control
	if panel == null:
		return
	panel.anchor_left = QUESTION_PANEL_LEFT_ANCHOR
	panel.anchor_right = QUESTION_PANEL_RIGHT_ANCHOR
	panel.offset_left = 0.0
	panel.offset_right = 0.0
	var inset := QUESTION_CHOICE_HORIZONTAL_INSET_RATIO
	for button in buttons:
		button.anchor_left = inset
		button.anchor_right = 1.0 - inset
		button.offset_left = 0.0
		button.offset_right = 0.0


func _visible_sprite_top(actor: Sprite2D) -> float:
	return _visible_sprite_bounds(actor).position.y


func _visible_sprite_bounds(actor: Sprite2D, include_canvas_transform := false) -> Rect2:
	if actor == null or actor.texture == null:
		return Rect2()
	var fallback_transform := actor.get_global_transform_with_canvas() if include_canvas_transform else actor.get_global_transform()
	var fallback_rect: Rect2 = fallback_transform * actor.get_rect()
	var texture_path := String(actor.texture.resource_path)
	var visible_rect: Rect2i
	if _visible_bounds_cache.has(texture_path):
		visible_rect = _visible_bounds_cache[texture_path]
	else:
		var image := Image.new()
		var image_error := image.load(ProjectSettings.globalize_path(texture_path)) if texture_path.begins_with("res://") else ERR_FILE_NOT_FOUND
		if image_error != OK:
			image = actor.texture.get_image()
		visible_rect = _alpha_content_rect(image)
		_visible_bounds_cache[texture_path] = visible_rect
	if visible_rect.size == Vector2i.ZERO:
		return fallback_rect
	var texture_size := Vector2(actor.texture.get_size())
	var local_visible_rect := Rect2(Vector2(visible_rect.position) - texture_size * 0.5, Vector2(visible_rect.size))
	var sprite_transform := actor.get_global_transform_with_canvas() if include_canvas_transform else actor.get_global_transform()
	return sprite_transform * local_visible_rect


func _alpha_content_rect(image: Image) -> Rect2i:
	if image == null or image.is_empty():
		return Rect2i()
	const ALPHA_THRESHOLD := 0.25
	const MIN_VISIBLE_PIXELS_PER_ROW := 3
	for y in range(image.get_height()):
		var visible_pixels := 0
		for x in range(image.get_width()):
			if image.get_pixel(x, y).a >= ALPHA_THRESHOLD:
				visible_pixels += 1
				if visible_pixels >= MIN_VISIBLE_PIXELS_PER_ROW:
					# Only the top edge controls the placement; keep the rest of the
					# texture bounds to avoid an unnecessary full-image scan.
					return Rect2i(0, y, image.get_width(), image.get_height() - y)
	return Rect2i()


func _position_health_indicator(actor: Sprite2D, frame: Sprite2D, health_node: Node2D, center_y: float) -> void:
	if actor == null or frame == null or health_node == null or actor.texture == null or frame.texture == null:
		return
	var viewport_size := get_viewport_rect().size
	var frame_size := frame.get_rect().size * frame.global_scale.abs()
	var center_x := clampf(actor.global_position.x, frame_size.x * 0.5 + HUD_EDGE_PADDING, viewport_size.x - frame_size.x * 0.5 - HUD_EDGE_PADDING)
	frame.position = Vector2(center_x, center_y)
	health_node.position = Vector2(center_x - HEALTH_ROW_WIDTH * 0.5, center_y)
	var hearts := health_node.get_node_or_null("Hearts") as Control
	if hearts != null:
		hearts.position = Vector2.ZERO
		hearts.size = Vector2(HEALTH_ROW_WIDTH, HEALTH_ROW_HEIGHT)


func _show_question_load_failure() -> void:
	_stop_question_timer()
	if _question_timer_label != null:
		_question_timer_label.text = "--:--"
	disable_buttons()
	for button in buttons:
		button.text = ""
	var raw_error_code: Variant = _provider.get("last_load_error_code") if _provider != null else ""
	var error_code := str(raw_error_code) if raw_error_code != null else ""
	if _provider != null:
		var raw_selection_error: Variant = _provider.get("last_selection_error_code")
		var selection_error := str(raw_selection_error) if raw_selection_error != null else ""
		if not selection_error.is_empty():
			error_code = selection_error
	if error_code == "pool_exhausted":
		question_label.text = "No unused questions remain for this challenge."
		return
	if error_code == "network":
		_network_retry_available = true
		question_label.text = "Connection lost. Retry to continue this battle."
		buttons[0].text = "Retry Questions"
		buttons[0].disabled = false
		return
	question_label.text = "No questions are available for this challenge."


func _retry_questions() -> void:
	if _network_retry_in_progress or not _network_retry_available or _provider == null:
		return
	_network_retry_available = false
	_network_retry_in_progress = true
	question_label.text = "Reconnecting... Loading questions..."
	disable_buttons()
	for button in buttons:
		button.text = ""
	var loaded: Variant = await _provider.call("load_questions")
	if loaded is Array:
		questions = Array(loaded)
	elif _provider.has_method("get_questions"):
		var provider_questions: Variant = _provider.call("get_questions")
		questions = Array(provider_questions) if provider_questions is Array else []
	else:
		questions = []
	_network_retry_in_progress = false
	if questions.is_empty():
		_show_question_load_failure()
		return
	load_question()


func _finish_battle(success: bool) -> void:
	if _battle_finished_emitted:
		return
	_battle_finished_emitted = true
	_stop_question_timer()
	disable_buttons()
	# Keep the original final hit and result visible until the existing effect
	# finishes; the quest owner frees this scene when battle_finished is emitted.
	var terminal_effect: Node2D = enemy_effect if success else player_effect
	var animation := terminal_effect.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if animation != null and animation.is_playing():
		await animation.animation_finished
		# Let every animation_finished observer run before notifying the owner that
		# the overlay may be torn down.
		await get_tree().process_frame
	battle_finished.emit(success)


func _on_choice_a_pressed():
	if _network_retry_available:
		_retry_questions()
		return
	answer_selected(0)

func _on_choice_b_pressed():
	answer_selected(1)

func _on_choice_c_pressed():
	answer_selected(2)

func _on_choice_d_pressed():
	answer_selected(3)
