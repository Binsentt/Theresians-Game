extends AnimatedSprite2D

## Shared, deliberate-input greeting behavior for ordinary friendly civilians.
## Quest-critical NPCs keep their existing adapters and are not routed here.

@export var quest_ui_path: NodePath = NodePath("../../CanvasLayer/Panel")
@export var npc_display_name: String = ""
@export_multiline var greeting_message: String = ""
@export_multiline var greeting_before_wizard: String = ""
@export_multiline var greeting_after_wizard: String = ""

var _dialogue_active := false


func can_interact() -> bool:
	if _dialogue_active or _resolved_greeting_message().is_empty() or GameState.get_mode() != GameState.GameMode.EXPLORATION:
		return false
	var input_manager := get_node_or_null("/root/InputManager")
	if input_manager != null and input_manager.has_method("is_input_locked") and bool(input_manager.call("is_input_locked")):
		return false
	# Some supported worlds intentionally have no QuestUI host; _run_dialogue
	# falls back to the shared progression overlay there.
	return get_tree().current_scene != null


func interact() -> bool:
	if not can_interact():
		return false
	show_dialogue()
	return true


func show_dialogue() -> void:
	if _dialogue_active:
		return
	_dialogue_active = true
	GameState.push_mode(GameState.GameMode.DIALOGUE)
	_run_dialogue()


func _run_dialogue() -> void:
	var quest_ui := _get_quest_ui()
	var greeting := _resolved_greeting_message()
	if quest_ui != null and quest_ui.has_method("begin_dialogue") \
			and quest_ui.get("dialogue_panel") != null:
		await quest_ui.begin_dialogue([greeting], npc_display_name)
	else:
		# City and Pinehill use this shared greeting interaction without the older
		# Oakleaf QuestUI host. Reuse the existing fantasy dialogue overlay so the
		# interaction still renders and remains dismissible on those maps.
		var world := get_tree().current_scene
		if world == null:
			_finish_dialogue()
			return
		var overlay := load("res://ui/progression_dialogue_overlay.tscn").instantiate() as CanvasLayer
		world.add_child(overlay)
		await overlay.call("show_lines", [greeting], npc_display_name)
		if is_instance_valid(overlay):
			overlay.queue_free()
	_finish_dialogue()


func _resolved_greeting_message() -> String:
	var pre_wizard := greeting_before_wizard.strip_edges()
	var post_wizard := greeting_after_wizard.strip_edges()
	if bool(GameState.wizard_defeated) and not post_wizard.is_empty():
		return post_wizard
	if not pre_wizard.is_empty():
		return pre_wizard
	return greeting_message.strip_edges()


func _finish_dialogue() -> void:
	if GameState.get_mode() == GameState.GameMode.DIALOGUE:
		GameState.pop_mode()
	_dialogue_active = false


func hide_dialogue() -> void:
	_finish_dialogue()


func _get_quest_ui() -> Node:
	if quest_ui_path.is_empty():
		return null
	return get_node_or_null(quest_ui_path)
