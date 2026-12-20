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
var _escape_requested := false
var _escape_timer_was_running := false
var _escape_button: Button
var _escape_confirmation: ConfirmationDialog

func _ready():
	_create_question_timer_hud()
	_create_escape_battle_ui()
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


func _create_escape_battle_ui() -> void:
	var game_state := get_node_or_null("/root/GameState")
	var canvas := get_node_or_null("CanvasLayer") as CanvasLayer
	if game_state == null or canvas == null or not game_state.has_method("can_escape_current_encounter"):
		return
	if not bool(game_state.call("can_escape_current_encounter")):
		return

	_escape_button = Button.new()
	_escape_button.name = "EscapeBattleButton"
	_escape_button.text = "RUN"
	_escape_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_escape_button.offset_left = -92.0
	_escape_button.offset_top = -96.0
	_escape_button.offset_right = -20.0
	_escape_button.offset_bottom = -24.0
	_escape_button.custom_minimum_size = Vector2(72.0, 72.0)
	_escape_button.focus_mode = Control.FOCUS_NONE
	_escape_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_escape_button.process_mode = Node.PROCESS_MODE_ALWAYS
	_escape_button.visible = true
	_escape_button.z_as_relative = false
	_escape_button.z_index = 200
	_escape_button.add_theme_font_override("font", load(TIMER_FONT_PATH) as Font)
	_escape_button.add_theme_font_size_override("font_size", 8)
	_escape_button.add_theme_color_override("font_color", Color("#f2d273"))
	_escape_button.add_theme_color_override("font_hover_color", Color("#fff0bd"))
	_escape_button.add_theme_color_override("font_pressed_color", Color("#e1b74d"))
	_escape_button.add_theme_color_override("font_outline_color", Color.BLACK)
	_escape_button.add_theme_constant_override("outline_size", 3)
	_escape_button.add_theme_stylebox_override("normal", _make_escape_button_style(Color("#102447")))
	_escape_button.add_theme_stylebox_override("hover", _make_escape_button_style(Color("#1c3b68")))
	_escape_button.add_theme_stylebox_override("pressed", _make_escape_button_style(Color("#0a1832")))
	_escape_button.pressed.connect(_on_escape_battle_requested)
	canvas.add_child(_escape_button)

	_escape_confirmation = ConfirmationDialog.new()
	_escape_confirmation.name = "EscapeConfirmation"
	_escape_confirmation.title = "Leave Battle?"
	_escape_confirmation.dialog_text = "Return to the same challenge? You will not receive victory credit or a reward."
	_escape_confirmation.ok_button_text = "YES"
	_escape_confirmation.cancel_button_text = "NO"
	_escape_confirmation.exclusive = true
	_escape_confirmation.process_mode = Node.PROCESS_MODE_ALWAYS
	_escape_confirmation.unresizable = true
	_escape_confirmation.borderless = true
	_escape_confirmation.transient = true
	_escape_confirmation.mode = Window.MODE_WINDOWED
	_escape_confirmation.min_size = Vector2i(480, 180)
	_escape_confirmation.add_theme_stylebox_override("panel", _make_escape_dialog_panel())
	_escape_confirmation.add_theme_stylebox_override("titlebar", _make_escape_dialog_titlebar())
	_escape_confirmation.add_theme_stylebox_override("titlebar_selected", _make_escape_dialog_titlebar())
	_escape_confirmation.add_theme_color_override("title_color", Color("#f2d273"))
	_escape_confirmation.add_theme_font_override("title_font", load(TIMER_FONT_PATH) as Font)
	_escape_confirmation.add_theme_font_size_override("title_font_size", 9)
	_escape_confirmation.add_theme_color_override("font_color", Color("#f4efdc"))
	_escape_confirmation.add_theme_font_override("font", load(TIMER_FONT_PATH) as Font)
	_escape_confirmation.add_theme_font_size_override("font_size", 10)
	_escape_confirmation.confirmed.connect(_on_escape_battle_confirmed)
	_escape_confirmation.canceled.connect(_on_escape_battle_cancelled)
	_escape_confirmation.close_requested.connect(_on_escape_battle_cancelled)
	var prompt := _escape_confirmation.get_label()
	if prompt != null:
		prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for button in [_escape_confirmation.get_ok_button(), _escape_confirmation.get_cancel_button()]:
		button.add_theme_font_override("font", load(TIMER_FONT_PATH) as Font)
		button.add_theme_font_size_override("font_size", 9)
		button.add_theme_color_override("font_color", Color("#f2d273"))
		button.add_theme_color_override("font_hover_color", Color("#fff0bd"))
		button.add_theme_color_override("font_pressed_color", Color("#e1b74d"))
		button.add_theme_stylebox_override("normal", _make_escape_dialog_button_style(false))
		button.add_theme_stylebox_override("hover", _make_escape_dialog_button_style(true))
		button.add_theme_stylebox_override("pressed", _make_escape_dialog_button_style(false, true))
		button.add_theme_stylebox_override("focus", _make_escape_dialog_focus_style())
	_escape_confirmation.hide()
	canvas.add_child(_escape_confirmation)


func _make_escape_button_style(background: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = Color("#f2d273")
	style.set_border_width_all(3)
	style.set_corner_radius_all(36)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	return style


func _make_escape_dialog_panel() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#101e3b")
	style.border_color = Color("#f2d273")
	style.set_border_width_all(3)
	style.set_corner_radius_all(12)
	style.content_margin_left = 22.0
	style.content_margin_right = 22.0
	style.content_margin_top = 18.0
	style.content_margin_bottom = 18.0
	return style


func _make_escape_dialog_button_style(hovered: bool, pressed: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	if pressed:
		style.bg_color = Color("#0a1832")
	elif hovered:
		style.bg_color = Color("#1c3b68")
	else:
		style.bg_color = Color("#102447")
	style.border_color = Color("#f2d273")
	style.set_border_width_all(3)
	style.set_corner_radius_all(5)
	style.content_margin_left = 58.0
	style.content_margin_right = 58.0
	style.content_margin_top = 17.0
	style.content_margin_bottom = 17.0
	return style


func _make_escape_dialog_focus_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.border_color = Color("#f2d273")
	style.set_border_width_all(2)
	style.set_corner_radius_all(7)
	style.expand_margin_left = 2.0
	style.expand_margin_right = 2.0
	style.expand_margin_top = 2.0
	style.expand_margin_bottom = 2.0
	return style


func _make_escape_dialog_titlebar() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#101e3b")
	style.border_color = Color("#f2d273")
	style.border_width_bottom = 2
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 6.0
	return style


func _on_escape_battle_requested() -> void:
	if _battle_finished_emitted or _escape_confirmation == null:
		return
	var game_state := get_node_or_null("/root/GameState")
	if game_state == null or not bool(game_state.call("can_escape_current_encounter")):
		return
	_escape_timer_was_running = _question_timer != null and not _question_timer.is_stopped()
	if _escape_timer_was_running:
		_question_timer.paused = true
	disable_buttons()
	_escape_confirmation.popup_centered()

func _on_escape_battle_cancelled() -> void:
	if _battle_finished_emitted:
		return
	if _escape_confirmation != null:
		_escape_confirmation.hide()
	if _escape_timer_was_running and _question_timer != null and _question_active:
		_question_timer.paused = false
		for button in buttons:
			button.disabled = false
	_escape_timer_was_running = false


func _on_escape_battle_confirmed() -> void:
	if _battle_finished_emitted:
		return
	var game_state := get_node_or_null("/root/GameState")
	if game_state == null or not bool(game_state.call("can_escape_current_encounter")):
		_on_escape_battle_cancelled()
		return
	_escape_requested = true
	_battle_finished_emitted = true
	_question_active = false
	_question_epoch += 1
	if _question_timer != null:
		_question_timer.paused = false
		_question_timer.stop()
	disable_buttons()
	_escape_confirmation.hide()
	battle_finished.emit(false)


func was_escaped_by_player() -> bool:
	return _escape_requested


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
