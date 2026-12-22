extends Panel

## QuestUI keeps the existing quest/battle continuation, while the one Oakleaf
## DialoguePanel owns deliberate, one-line-at-a-time dialogue presentation.

signal dialogue_closed

const JOURNEY_COMPLETION_SCENE := preload("res://ui/journey_completion_screen.tscn")
const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const POST_COMPLETION_TEACHER_LINE := "Teacher: Congratulations, Math Champion. Keep practicing and keep learning."
const BATTLE_TRANSITION := preload("res://scripts/battle_transition.gd")
const DIALOGUE_PAGINATOR := preload("res://scripts/dialogue_paginator.gd")

@onready var quest_text: Label = get_node_or_null("QuestText") as Label
@onready var dialogue_panel: Control = get_node_or_null("../DialoguePanel") as Control
@onready var dialogue_label: Label = get_node_or_null("../DialoguePanel/DialogueLabel") as Label

var _dialogue_lines: Array[String] = []
var _dialogue_nameplate: PanelContainer
var _dialogue_speaker_label: Label
var _dialogue_line_index := 0
var _dialogue_active := false
var _scene_exiting := false
var _await_release_after_open := false
var _final_close_consumed := false
var _completion_presentation_shown := false
var _completion_returned_to_world := false
var _completion_hud_visibility: Array[Dictionary] = []
var _completion_mobile_visibility: Array[Dictionary] = []


func _ready() -> void:
	if dialogue_panel != null:
		# Match the compact owner reference on the preserved 1215x545 canvas.
		# Anchors keep the frame fixed to the lower-left area; longer dialogue is
		# paginated instead of changing the panel height or moving it upward.
		dialogue_panel.anchor_left = 0.055
		dialogue_panel.anchor_top = 0.675
		dialogue_panel.anchor_right = 0.725
		dialogue_panel.anchor_bottom = 0.875
		dialogue_panel.offset_left = 0.0
		dialogue_panel.offset_top = 0.0
		dialogue_panel.offset_right = 0.0
		dialogue_panel.offset_bottom = 0.0
		dialogue_panel.custom_minimum_size = Vector2.ZERO
		dialogue_panel.grow_vertical = Control.GROW_DIRECTION_END
	if dialogue_label != null:
		dialogue_label.anchor_left = 0.0
		dialogue_label.anchor_top = 0.0
		dialogue_label.anchor_right = 1.0
		dialogue_label.anchor_bottom = 1.0
		dialogue_label.offset_left = 24.0
		dialogue_label.offset_top = 14.0
		dialogue_label.offset_right = -24.0
		dialogue_label.offset_bottom = -14.0
		dialogue_label.custom_minimum_size = Vector2.ZERO
		dialogue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		dialogue_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dialogue_label.clip_text = true
		dialogue_label.add_theme_font_size_override("font_size", 18)
		_create_dialogue_nameplate()
	update_task_ui()


func _exit_tree() -> void:
	# Wake dialogue callers when navigation removes this scene. Otherwise they
	# remain suspended on dialogue_closed and retain the old UI/resources.
	_scene_exiting = true
	_close_dialogue()


func _process(_delta: float) -> void:
	if not _dialogue_active:
		return
	# CanvasLayer controls are laid out again when the game window or viewport
	# changes size. Keep the sibling speaker label attached to the dialogue
	# frame throughout those responsive layout updates.
	if dialogue_panel != null and dialogue_panel.visible and _dialogue_nameplate != null and _dialogue_nameplate.visible:
		_position_dialogue_nameplate()
	if _await_release_after_open:
		if not _is_interact_held():
			_await_release_after_open = false
		return
	if _consume_interact_press():
		_advance_dialogue_once()


func update_task_ui() -> void:
	if GameState.current_task_index >= GameState.tasks.size():
		visible = false
		return

	# GameHUD owns the single persistent Current Quest presentation. Keep this
	# legacy Panel only as the QuestUI bridge used by existing interaction scripts.
	if quest_text != null:
		quest_text.visible = false
	visible = true


func begin_dialogue(lines: Array, speaker_name: String = "") -> void:
	if _dialogue_active:
		return
	_dialogue_lines = _normalize_dialogue_lines(lines)
	if _dialogue_lines.is_empty():
		return

	_dialogue_active = true
	_dialogue_line_index = 0
	_final_close_consumed = false
	_set_dialogue_speaker(speaker_name)
	# The press that opened the real interaction must not consume line one.
	_await_release_after_open = true
	if dialogue_panel != null:
		dialogue_panel.visible = true
		_position_dialogue_nameplate()
	# Let anchors resolve at the current viewport size before wrapping.
	await get_tree().process_frame
	if _scene_exiting or not is_inside_tree():
		return
	if dialogue_label != null:
		var dialogue_font := dialogue_label.get_theme_font("font")
		var font_size := dialogue_label.get_theme_font_size("font_size")
		_dialogue_lines = DIALOGUE_PAGINATOR.paginate_lines(
			_dialogue_lines,
			dialogue_font,
			font_size,
			maxf(80.0, dialogue_panel.size.x - 56.0),
			2,
			speaker_name
		)
	if _dialogue_lines.is_empty():
		_close_dialogue()
		return
	_dialogue_line_index = 0
	_render_dialogue_line()
	await dialogue_closed


func show_completed_with_dialogue(speaker_name: String = "") -> void:
	if GameState.current_task_index >= GameState.tasks.size():
		return

	var current_task_data: Dictionary = GameState.tasks[GameState.current_task_index]
	await begin_dialogue(current_task_data.get("dialogue", []), speaker_name)
	if _scene_exiting or not is_inside_tree():
		return

	if current_task_data.has("next_scene"):
		if not GameState.playtime_authorized:
			return
		var player := get_tree().get_first_node_in_group("player_character") as Node2D
		var source_position := player.global_position if player != null else GameState.player_position
		var source_scene := get_tree().current_scene
		var source_scene_path := source_scene.scene_file_path if source_scene != null else GameState.current_scene_path
		GameState.begin_encounter({
			"encounter_id": "oakleaf_bandits1" if GameState.current_task_index == 2 else "quest_task_%d" % GameState.current_task_index,
			"source_scene_path": source_scene_path,
			"source_position": source_position,
			"quest_checkpoint": GameState.current_task_index,
			"escape_allowed": GameState.current_task_index == 2,
			"question_scope": current_task_data.get("question_scope", {}),
		})

		var battle_scene_path: String = current_task_data["next_scene"]
		if GameState.gender == "female" and battle_scene_path == "res://Battle/Battle-Enemy/male_vs_bandit.tscn":
			battle_scene_path = "res://Battle/Battle-Enemy/female_vs_bandit.tscn"
		await BATTLE_TRANSITION.play(source_scene)
		if not is_instance_valid(source_scene):
			return
		var battle_scene = load(battle_scene_path).instantiate()
		# Original VS art uses viewport coordinates. Keep it outside the world's
		# Camera2D transform while retaining the encounter world for its return.
		var battle_layer := CanvasLayer.new()
		battle_layer.name = "OriginalBattlePresentation"
		battle_layer.layer = -1
		var world_canvas := source_scene as CanvasItem
		var world_was_visible := world_canvas.visible
		world_canvas.hide()
		get_tree().current_scene.add_child(battle_layer)
		var question_layer := battle_scene.get_node("CanvasLayer") as CanvasLayer
		question_layer.layer = 0
		battle_layer.add_child(battle_scene)
		GameState.begin_battle(battle_scene)
		visible = false

		var battle_won: bool = await battle_scene.battle_finished
		var escaped: bool = battle_scene.has_method("was_escaped_by_player") and bool(battle_scene.call("was_escaped_by_player"))
		battle_layer.queue_free()
		world_canvas.visible = world_was_visible
		visible = true
		if escaped:
			var escape_result: Dictionary = GameState.record_encounter_escape()
			if bool(escape_result.get("success", false)):
				update_task_ui()
				return
		if not battle_won:
			var loss_result: Dictionary = GameState.record_encounter_loss()
			if bool(loss_result.get("game_over", false)):
				return
			update_task_ui()
			return
		GameState.record_encounter_victory()

	var completed_task_index := GameState.current_task_index
	var completion_event := {
		"type": "task_completed" if current_task_data.has("next_scene") else "quest_completed",
		"key": "quest:main:task:%d:complete" % completed_task_index,
		"title": "Task %d Complete" % (completed_task_index + 1),
		"description": "Battle completed" if current_task_data.has("next_scene") else "Teacher conversation completed",
		"source": "quest_ui",
		"reason": "battle_victory" if current_task_data.has("next_scene") else "teacher_task_completed",
	}
	# First Bandit starts the multi-bandit Oakleaf objective; it does not
	# complete that objective. Keep the state advance and save, but present the
	# authoritative next quest instead of the legacy "Task 3 Complete" notice.
	if completed_task_index == 2 and current_task_data.has("next_scene"):
		completion_event = {
			"type": "quest_updated",
			"key": "quest:oakleaf:first-bandit:defeated",
			"title": "Defeat All Bandits",
			"description": "First Bandit defeated. Continue defeating the Oakleaf Bandits.",
			"source": "quest_ui",
			"reason": "first_bandit_victory",
		}
	GameState.advance_task_and_save(completion_event)

	# Ordinary NPC greetings still use this shared host after the last quest.
	update_task_ui()


func play_teacher_dialogue() -> void:
	# TeacherTaskInteraction continues to own the DIALOGUE mode frame and its
	# one-shot guard. This method only runs the existing quest continuation.
	if GameState.has_method("is_city_school_active") \
			and bool(GameState.call("is_city_school_active")):
		var school_task: Dictionary = GameState.tasks[GameState.CITY_SCHOOL_TASK_INDEX]
		await begin_dialogue(school_task.get("dialogue", []), "Teacher")
		if _scene_exiting or not is_inside_tree():
			return
		GameState.complete_city_school_teacher()
		update_task_ui()
		return
	if GameState.has_method("is_oakleaf_return_to_teacher_active") \
			and bool(GameState.call("is_oakleaf_return_to_teacher_active")):
		var return_task: Dictionary = GameState.tasks[GameState.current_task_index]
		await begin_dialogue(return_task.get("dialogue", []), "Teacher")
		if _scene_exiting or not is_inside_tree():
			return
		GameState.complete_oakleaf_teacher_return()
		update_task_ui()
		return
	if GameState.has_method("is_final_teacher_active") \
			and bool(GameState.call("is_final_teacher_active")):
		var final_task: Dictionary = GameState.tasks[GameState.FINAL_TEACHER_TASK_INDEX]
		await begin_dialogue(final_task.get("dialogue", []), "Teacher")
		if _scene_exiting or not is_inside_tree():
			return
		if not GameState.playtime_authorized:
			return
		var player := get_tree().get_first_node_in_group("player_character") as Node2D
		var source_scene := get_tree().current_scene as Node2D
		if source_scene == null:
			return
		var source_position := player.global_position if player != null else GameState.player_position
		await BATTLE_TRANSITION.play(source_scene)
		if _scene_exiting or not is_inside_tree() or not is_instance_valid(source_scene):
			return
		GameState.begin_encounter({
			"encounter_id": String(final_task.get("encounter_id", "final_teacher")),
			"source_scene_path": source_scene.scene_file_path,
			"source_position": source_position,
			"quest_checkpoint": GameState.current_task_index,
			"question_scope": Dictionary(final_task.get("question_scope", {"difficulty": "Difficult"})),
		})
		var battle_scene_path := String(final_task.get("female_battle_scene", "")) if GameState.gender == "female" else String(final_task.get("male_battle_scene", ""))
		var battle_scene: Node = load(battle_scene_path).instantiate()
		var battle_layer := CanvasLayer.new()
		battle_layer.name = "OriginalBattlePresentation"
		battle_layer.layer = -1
		var world_was_visible := source_scene.visible
		source_scene.hide()
		source_scene.add_child(battle_layer)
		var question_layer := battle_scene.get_node_or_null("CanvasLayer") as CanvasLayer
		if question_layer != null:
			question_layer.layer = 0
		battle_layer.add_child(battle_scene)
		GameState.begin_battle(battle_scene)
		visible = false
		var battle_won: bool = await battle_scene.battle_finished
		if is_instance_valid(battle_layer):
			battle_layer.queue_free()
		if is_instance_valid(source_scene):
			source_scene.visible = world_was_visible
		visible = true
		if battle_won:
			var victory: Dictionary = GameState.record_encounter_victory()
			var progression: Dictionary = victory.get("progression", {})
			if bool(progression.get("changed", false)):
				# Only the first authoritative final-teacher victory receives the epilogue.
				await begin_dialogue(final_task.get("victory_dialogue", []), "Teacher")
				var returned_to_world: bool = await _show_journey_completion()
				if not returned_to_world:
					return
		else:
			GameState.record_encounter_loss()
		update_task_ui()
		return
	if GameState.journey_complete and _is_school_scene():
		await begin_dialogue([POST_COMPLETION_TEACHER_LINE], "Teacher")
		if _scene_exiting or not is_inside_tree():
			return
		update_task_ui()
		return
	await show_completed_with_dialogue("Teacher")


func _show_journey_completion() -> bool:
	if _completion_presentation_shown:
		return _completion_returned_to_world
	if not GameState.journey_complete or not GameState.final_teacher_defeated:
		return true
	_completion_presentation_shown = true
	_completion_returned_to_world = false
	var world := get_tree().current_scene
	if world == null:
		return true
	var game_hud := world.get_node_or_null("GameHUD")
	var mobile_controls := world.get_node_or_null("MobileControls")
	_completion_hud_visibility = _set_canvas_layer_children_visible(game_hud, false)
	_completion_mobile_visibility = _set_canvas_layer_children_visible(mobile_controls, false)
	GameState.push_mode(GameState.GameMode.CUTSCENE)
	MusicManager.play_track(MusicManager.TRACK_ENDING)
	var completion_screen := JOURNEY_COMPLETION_SCENE.instantiate() as CanvasLayer
	if completion_screen == null:
		_restore_canvas_layer_children(_completion_hud_visibility)
		_restore_canvas_layer_children(_completion_mobile_visibility)
		GameState.pop_mode()
		MusicManager.play_for_scene(world.scene_file_path)
		_completion_returned_to_world = true
		return true
	completion_screen.name = "JourneyCompletionScreen"
	world.add_child(completion_screen)
	await completion_screen.closed
	var selected_action := String(completion_screen.get("selected_action"))
	completion_screen.queue_free()
	if selected_action == "main_menu":
		GameState.set_mode(GameState.GameMode.MENU)
		var scene_change_error := get_tree().change_scene_to_file(MAIN_MENU_SCENE)
		if scene_change_error == OK:
			return false
		GameState.set_mode(GameState.GameMode.EXPLORATION)
		_restore_canvas_layer_children(_completion_hud_visibility)
		_restore_canvas_layer_children(_completion_mobile_visibility)
		MusicManager.play_for_scene(world.scene_file_path)
		_completion_returned_to_world = true
		return true
	_restore_canvas_layer_children(_completion_hud_visibility)
	_restore_canvas_layer_children(_completion_mobile_visibility)
	GameState.pop_mode()
	MusicManager.play_for_scene(world.scene_file_path)
	_completion_returned_to_world = true
	return true


func _set_canvas_layer_children_visible(canvas_layer: Node, should_be_visible: bool) -> Array[Dictionary]:
	var previous_visibility: Array[Dictionary] = []
	if canvas_layer == null:
		return previous_visibility
	for child in canvas_layer.get_children():
		if child is CanvasItem:
			previous_visibility.append({"node": child, "visible": (child as CanvasItem).visible})
			(child as CanvasItem).visible = should_be_visible
	return previous_visibility


func _restore_canvas_layer_children(previous_visibility: Array[Dictionary]) -> void:
	for entry in previous_visibility:
		var node := entry.get("node") as CanvasItem
		if node != null and is_instance_valid(node):
			node.visible = bool(entry.get("visible", true))
	previous_visibility.clear()


func _is_school_scene() -> bool:
	var current_scene := get_tree().current_scene
	return current_scene != null and current_scene.scene_file_path == "res://interiors/school.tscn"


func is_dialogue_active() -> bool:
	return _dialogue_active


func get_dialogue_line_index() -> int:
	return _dialogue_line_index


func _advance_dialogue_once() -> void:
	if not _dialogue_active:
		return
	if _dialogue_line_index + 1 < _dialogue_lines.size():
		_dialogue_line_index += 1
		_await_release_after_open = true
		_render_dialogue_line()
		return
	if _final_close_consumed:
		return
	_final_close_consumed = true
	_close_dialogue()


func _render_dialogue_line() -> void:
	if dialogue_label != null:
		dialogue_label.text = _dialogue_lines[_dialogue_line_index]
	if dialogue_panel != null:
		dialogue_panel.visible = true
		_position_dialogue_nameplate()


func _close_dialogue() -> void:
	if not _dialogue_active:
		return
	_dialogue_active = false
	_await_release_after_open = false
	if dialogue_panel != null:
		dialogue_panel.visible = false
	if _dialogue_nameplate != null:
		_dialogue_nameplate.hide()
	dialogue_closed.emit()


func _create_dialogue_nameplate() -> void:
	if dialogue_panel == null or dialogue_label == null:
		return
	var layer := dialogue_panel.get_parent()
	if layer == null:
		return
	_dialogue_nameplate = layer.get_node_or_null("DialogueNameplate") as PanelContainer
	if _dialogue_nameplate == null:
		_dialogue_nameplate = PanelContainer.new()
		_dialogue_nameplate.name = "DialogueNameplate"
		_dialogue_nameplate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var nameplate_style := StyleBoxFlat.new()
		nameplate_style.bg_color = Color(0.0431373, 0.0627451, 0.141176, 1.0)
		nameplate_style.border_color = Color(0.94902, 0.823529, 0.443137, 1.0)
		nameplate_style.set_border_width_all(2)
		nameplate_style.set_corner_radius_all(4)
		nameplate_style.content_margin_left = 12.0
		nameplate_style.content_margin_right = 12.0
		nameplate_style.content_margin_top = 5.0
		nameplate_style.content_margin_bottom = 5.0
		_dialogue_nameplate.add_theme_stylebox_override("panel", nameplate_style)
		_dialogue_speaker_label = Label.new()
		_dialogue_speaker_label.name = "SpeakerNameLabel"
		_dialogue_speaker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_dialogue_speaker_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_dialogue_speaker_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_dialogue_speaker_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dialogue_nameplate.add_child(_dialogue_speaker_label)
		# QuestUI creates this in _ready while its CanvasLayer is still entering
		# the tree. Defer insertion so Godot does not reject the child.
		layer.add_child.call_deferred(_dialogue_nameplate)
	if not is_instance_valid(_dialogue_speaker_label):
		_dialogue_speaker_label = _dialogue_nameplate.get_node_or_null("SpeakerNameLabel") as Label
	if _dialogue_speaker_label == null:
		_dialogue_speaker_label = Label.new()
		_dialogue_speaker_label.name = "SpeakerNameLabel"
		_dialogue_speaker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_dialogue_speaker_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_dialogue_speaker_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_dialogue_speaker_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dialogue_nameplate.add_child(_dialogue_speaker_label)
	var font := dialogue_label.get_theme_font("font")
	if font != null:
		_dialogue_speaker_label.add_theme_font_override("font", font)
	_dialogue_speaker_label.add_theme_font_size_override("font_size", 14)
	_dialogue_speaker_label.add_theme_color_override("font_color", Color(0.95, 0.82, 0.44, 1.0))
	_dialogue_speaker_label.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.10, 1.0))
	_dialogue_speaker_label.add_theme_constant_override("outline_size", 2)
	_dialogue_nameplate.hide()


func _set_dialogue_speaker(speaker_name: String) -> void:
	if _dialogue_nameplate == null or _dialogue_speaker_label == null:
		return
	_dialogue_speaker_label.text = speaker_name.strip_edges()
	_dialogue_nameplate.visible = not _dialogue_speaker_label.text.is_empty()
	_position_dialogue_nameplate()


func _position_dialogue_nameplate() -> void:
	if _dialogue_nameplate == null or dialogue_panel == null:
		return
	_dialogue_nameplate.position = dialogue_panel.position + Vector2(0.0, -42.0)
	_dialogue_nameplate.custom_minimum_size = Vector2(242.0, 45.0)
	_dialogue_nameplate.size = Vector2(242.0, 45.0)


func _normalize_dialogue_lines(lines: Array) -> Array[String]:
	var normalized: Array[String] = []
	for line_value in lines:
		var line := String(line_value).strip_edges()
		if not line.is_empty():
			normalized.append(line)
	return normalized


func _is_interact_held() -> bool:
	return InputManager.is_interact_pressed()


func _consume_interact_press() -> bool:
	return InputManager.consume_interact_just_pressed()
