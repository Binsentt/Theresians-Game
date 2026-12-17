extends Node2D

const QuestionProviderScript = preload("res://scripts/question_provider.gd")

const DEFAULT_QUESTION_DURATION_SECONDS := 120.0
const QUESTION_TIMEOUT_FEEDBACK_SECONDS := 0.7
const TIMER_LEFT := 190.0
const TIMER_TOP := 12.0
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

func _ready():
	_create_question_timer_hud()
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
