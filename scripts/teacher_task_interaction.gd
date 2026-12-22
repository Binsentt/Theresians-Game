extends Node

## Reusable Teacher target for the mobile exploration InteractionManager.
## Narrative, battle, and completion semantics remain in QuestUI; this adapter
## only gates the interaction and owns its temporary DIALOGUE mode push.

@export var quest_ui_path: NodePath = NodePath("../CanvasLayer/Panel")

const COMPONENT_NAME := "TeacherTaskInteraction"
const TARGET_SENSOR_WORLD_SIZE := Vector2(72.0, 40.0)

var _active: bool = false
var _scene_exiting: bool = false


static func install_for_scene(
		world: Node2D,
		component_script: Script,
		sensor_world_size: Vector2 = TARGET_SENSOR_WORLD_SIZE
) -> void:
	if world == null or component_script == null:
		return
	var teacher := world.get_node_or_null("Teacher") as Node2D
	var sensor := world.get_node_or_null("Teacher/Area2D2") as Area2D
	if teacher == null or sensor == null:
		return

	if not teacher.has_method("interact") or not teacher.has_method("can_interact"):
		var target := teacher.get_node_or_null(COMPONENT_NAME)
		if target == null:
			target = component_script.new() as Node
			if target == null:
				return
			target.name = COMPONENT_NAME
			target.set("quest_ui_path", NodePath("../../CanvasLayer/Panel"))
			teacher.add_child(target)
		sensor.set("interaction_target_path", NodePath("../" + COMPONENT_NAME))
	else:
		sensor.set("interaction_target_path", NodePath(".."))

	# Resize only the proximity sensor. The Teacher sprite, position, movement,
	# and physical foot collision remain unchanged.
	var collision := sensor.get_node_or_null("CollisionShape2D") as CollisionShape2D
	var rectangle := collision.shape as RectangleShape2D if collision != null else null
	if rectangle == null:
		return
	var teacher_world_scale := teacher.global_scale.abs()
	if teacher_world_scale.x <= 0.0 or teacher_world_scale.y <= 0.0 \
			or rectangle.size.x <= 0.0 or rectangle.size.y <= 0.0:
		return
	sensor.scale = Vector2(
		sensor_world_size.x / (rectangle.size.x * teacher_world_scale.x),
		sensor_world_size.y / (rectangle.size.y * teacher_world_scale.y)
	)


func _exit_tree() -> void:
	_scene_exiting = true
	# Scene changes can free the adapter while the awaited dialogue coroutine is
	# still suspended. Release the mode frame and guard so exploration cannot be
	# left blocked by a stale Teacher interaction.
	if _active:
		_finish_interaction()


func can_interact() -> bool:
	var is_initial_teacher_task := GameState.current_task_index == 1
	var is_oakleaf_return := GameState.has_method("is_oakleaf_return_to_teacher_active") \
			and bool(GameState.call("is_oakleaf_return_to_teacher_active"))
	var is_city_school := GameState.has_method("is_city_school_active") \
			and bool(GameState.call("is_city_school_active")) \
			and _is_school_scene()
	var is_final_teacher := GameState.has_method("is_final_teacher_active") \
			and bool(GameState.call("is_final_teacher_active")) \
			and _is_school_scene()
	var is_post_completion_teacher := bool(GameState.journey_complete) and _is_school_scene()
	if _active or (not is_initial_teacher_task and not is_oakleaf_return and not is_city_school and not is_final_teacher and not is_post_completion_teacher):
		return false
	if GameState.get_mode() != GameState.GameMode.EXPLORATION:
		return false
	if _is_input_locked():
		return false
	return _get_quest_ui() != null


func interact() -> bool:
	if not can_interact():
		return false

	_active = true
	GameState.push_mode(GameState.GameMode.DIALOGUE)
	_run_teacher_dialogue()
	return true


func _run_teacher_dialogue() -> void:
	var quest_ui := _get_quest_ui()
	if quest_ui == null or not quest_ui.has_method("play_teacher_dialogue"):
		_finish_interaction()
		return
	await quest_ui.play_teacher_dialogue()
	# _exit_tree already releases this interaction's mode when navigation
	# interrupts the dialogue. Do not pop a newer scene's DIALOGUE mode later.
	if not _scene_exiting and is_inside_tree():
		_finish_interaction()


func _finish_interaction() -> void:
	# Pop only the DIALOGUE mode this adapter pushed. A battle/cutscene mode
	# introduced by existing QuestUI content remains owned by that content.
	if GameState.get_mode() == GameState.GameMode.DIALOGUE:
		GameState.pop_mode()
	_active = false


func _get_quest_ui() -> Node:
	if quest_ui_path.is_empty():
		return null
	return get_node_or_null(quest_ui_path)


func _is_input_locked() -> bool:
	var input_manager := get_node_or_null("/root/InputManager")
	return input_manager == null \
			or not input_manager.has_method("is_input_locked") \
			or bool(input_manager.call("is_input_locked"))


func _is_school_scene() -> bool:
	var current_scene := get_tree().current_scene
	return current_scene != null \
			and current_scene.scene_file_path == "res://interiors/school.tscn"
