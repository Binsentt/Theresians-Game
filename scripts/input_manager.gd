extends Node

signal input_lock_changed(is_locked: bool)

const DIRECTION_LEFT := "left"
const DIRECTION_RIGHT := "right"
const DIRECTION_UP := "up"
const DIRECTION_DOWN := "down"
const ACTION_MOVE_LEFT: StringName = &"ui_left"
const ACTION_MOVE_RIGHT: StringName = &"ui_right"
const ACTION_MOVE_UP: StringName = &"ui_up"
const ACTION_MOVE_DOWN: StringName = &"ui_down"
const ACTION_INTERACT: StringName = &"interact"
const DIRECTION_ACTIONS := {
	DIRECTION_LEFT: ACTION_MOVE_LEFT,
	DIRECTION_RIGHT: ACTION_MOVE_RIGHT,
	DIRECTION_UP: ACTION_MOVE_UP,
	DIRECTION_DOWN: ACTION_MOVE_DOWN,
}

var movement_vector: Vector2 = Vector2.ZERO
var interact_pressed: bool = false
var interact_just_pressed: bool = false
var _input_lock_reasons: Dictionary = {}

var _mobile_left: bool = false
var _mobile_right: bool = false
var _mobile_up: bool = false
var _mobile_down: bool = false
var _keyboard_left: bool = false
var _keyboard_right: bool = false
var _keyboard_up: bool = false
var _keyboard_down: bool = false
var _mobile_interact_pressed: bool = false
var _interact_edge_frame: int = -1
var _direction_press_sequence: int = 0
var _direction_press_order := {
	DIRECTION_LEFT: 0,
	DIRECTION_RIGHT: 0,
	DIRECTION_UP: 0,
	DIRECTION_DOWN: 0,
}


func _ready() -> void:
	# Restore the preserved E/Space interaction mapping only when absent.
	# Keep existing configured bindings and menu/text-entry actions intact.
	if not InputMap.has_action(ACTION_INTERACT):
		InputMap.add_action(ACTION_INTERACT)
		var letter := InputEventKey.new()
		letter.physical_keycode = KEY_E
		InputMap.action_add_event(ACTION_INTERACT, letter)
		var space := InputEventKey.new()
		space.keycode = KEY_SPACE
		InputMap.action_add_event(ACTION_INTERACT, space)
	call_deferred("_connect_lifecycle_signals")


func _exit_tree() -> void:
	clear_mobile_state()


func _connect_lifecycle_signals() -> void:
	if not is_inside_tree():
		return

	var game_state := get_node_or_null("/root/GameState")
	if game_state != null and game_state.has_signal("mode_changed"):
		var mode_changed_callback := Callable(self, "_on_game_mode_changed")
		if not game_state.is_connected("mode_changed", mode_changed_callback):
			game_state.connect("mode_changed", mode_changed_callback)

	var scene_tree := get_tree()
	if scene_tree != null and not scene_tree.scene_changed.is_connected(_on_scene_changed):
		scene_tree.scene_changed.connect(_on_scene_changed)

func _input(event: InputEvent) -> void:
	if not is_input_locked():
		var is_key_echo := event is InputEventKey and (event as InputEventKey).echo
		if not is_key_echo:
			for direction in DIRECTION_ACTIONS:
				var action: StringName = DIRECTION_ACTIONS[direction]
				if not InputMap.has_action(action):
					continue
				if event.is_action_pressed(action):
					_set_keyboard_direction(direction, true)
				elif event.is_action_released(action):
					_set_keyboard_direction(direction, false)

	# Capture short keyboard taps even when both events arrive between frames.
	if not is_input_locked() and event.is_action(ACTION_INTERACT):
		_update_interact_state()


func _process(_delta: float) -> void:
	if is_input_locked():
		clear_mobile_state()
		return

	_sync_keyboard_directions()
	movement_vector = _get_movement_vector()
	if Engine.get_process_frames() > _interact_edge_frame + 1:
		interact_just_pressed = false
	_update_interact_state()


func _update_interact_state() -> void:
	var held := _mobile_interact_pressed or _keyboard_interact_held()
	if held and not interact_pressed:
		interact_just_pressed = true
		_interact_edge_frame = Engine.get_process_frames()
	interact_pressed = held


func _keyboard_interact_held() -> bool:
	return InputMap.has_action(ACTION_INTERACT) and Input.is_action_pressed(ACTION_INTERACT)

func get_movement_vector() -> Vector2:
	return movement_vector

func is_interact_pressed() -> bool:
	return interact_pressed

func is_interact_just_pressed() -> bool:
	return consume_interact_just_pressed()

func consume_interact_just_pressed() -> bool:
	var was_just_pressed := interact_just_pressed
	interact_just_pressed = false
	return was_just_pressed

func set_mobile_direction(direction: StringName, held: bool) -> void:
	if is_input_locked():
		return

	match String(direction):
		DIRECTION_LEFT, DIRECTION_RIGHT, DIRECTION_UP, DIRECTION_DOWN:
			_set_mobile_direction(String(direction), held)

func _set_mobile_direction(direction: String, held: bool) -> void:
	var was_held := _mobile_direction_is_held(direction)
	if was_held == held:
		return
	match direction:
		DIRECTION_LEFT:
			_mobile_left = held
		DIRECTION_RIGHT:
			_mobile_right = held
		DIRECTION_UP:
			_mobile_up = held
		DIRECTION_DOWN:
			_mobile_down = held
	if held:
		_record_direction_press(direction)

func _set_keyboard_direction(direction: String, held: bool) -> void:
	var was_held := _keyboard_direction_is_held(direction)
	if was_held == held:
		return
	match direction:
		DIRECTION_LEFT:
			_keyboard_left = held
		DIRECTION_RIGHT:
			_keyboard_right = held
		DIRECTION_UP:
			_keyboard_up = held
		DIRECTION_DOWN:
			_keyboard_down = held
	if held:
		_record_direction_press(direction)

func _record_direction_press(direction: String) -> void:
	_direction_press_sequence += 1
	_direction_press_order[direction] = _direction_press_sequence

func _sync_keyboard_directions() -> void:
	for direction in DIRECTION_ACTIONS:
		var action: StringName = DIRECTION_ACTIONS[direction]
		var held := InputMap.has_action(action) and Input.is_action_pressed(action)
		_set_keyboard_direction(direction, held)

func _mobile_direction_is_held(direction: String) -> bool:
	match direction:
		DIRECTION_LEFT:
			return _mobile_left
		DIRECTION_RIGHT:
			return _mobile_right
		DIRECTION_UP:
			return _mobile_up
		DIRECTION_DOWN:
			return _mobile_down
	return false

func _keyboard_direction_is_held(direction: String) -> bool:
	match direction:
		DIRECTION_LEFT:
			return _keyboard_left
		DIRECTION_RIGHT:
			return _keyboard_right
		DIRECTION_UP:
			return _keyboard_up
		DIRECTION_DOWN:
			return _keyboard_down
	return false

func _direction_is_held(direction: String) -> bool:
	return _mobile_direction_is_held(direction) or _keyboard_direction_is_held(direction)

func set_mobile_interact_pressed(held: bool) -> void:
	if is_input_locked():
		return

	_mobile_interact_pressed = held
	_update_interact_state()

func clear_mobile_state() -> void:
	_mobile_left = false
	_mobile_right = false
	_mobile_up = false
	_mobile_down = false
	_mobile_interact_pressed = false
	movement_vector = Vector2.ZERO
	interact_pressed = _keyboard_interact_held()
	interact_just_pressed = false

func lock_input(reason: String = "global") -> void:
	var was_locked := is_input_locked()
	var normalized_reason := reason.strip_edges()
	if normalized_reason.is_empty():
		normalized_reason = "global"
	_input_lock_reasons[normalized_reason] = true
	clear_mobile_state()
	if not was_locked:
		input_lock_changed.emit(true)

func unlock_input(reason: String = "global") -> void:
	var was_locked := is_input_locked()
	var normalized_reason := reason.strip_edges()
	if normalized_reason.is_empty():
		normalized_reason = "global"
	_input_lock_reasons.erase(normalized_reason)
	interact_pressed = _keyboard_interact_held()
	interact_just_pressed = false
	if was_locked and not is_input_locked():
		input_lock_changed.emit(false)

func is_input_locked() -> bool:
	return not _input_lock_reasons.is_empty()

# Keep walking cardinal: the most recently pressed held direction wins, and an
# older held direction resumes when that newer direction is released.
func _get_movement_vector() -> Vector2:
	var selected_direction := ""
	var selected_order := -1
	for direction in DIRECTION_ACTIONS:
		if _direction_is_held(direction) and int(_direction_press_order[direction]) > selected_order:
			selected_direction = direction
			selected_order = int(_direction_press_order[direction])
	match selected_direction:
		DIRECTION_LEFT:
			return Vector2.LEFT
		DIRECTION_RIGHT:
			return Vector2.RIGHT
		DIRECTION_UP:
			return Vector2.UP
		DIRECTION_DOWN:
			return Vector2.DOWN
	return Vector2.ZERO

func _on_game_mode_changed(_previous_mode: Variant, current_mode: Variant) -> void:
	if current_mode == GameState.GameMode.DIALOGUE:
		_mobile_left = false
		_mobile_right = false
		_mobile_up = false
		_mobile_down = false
		movement_vector = Vector2.ZERO
	elif current_mode != GameState.GameMode.EXPLORATION:
		clear_mobile_state()


func _on_scene_changed() -> void:
	clear_mobile_state()
