extends Node

const PLAYER_SCENE := preload("res://player/player_male.tscn")

var checks := 0
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var input_manager := get_node_or_null("/root/InputManager")
	_expect(input_manager != null, "InputManager autoload exists")
	if input_manager == null:
		_finish()
		return
	var player := PLAYER_SCENE.instantiate() as CharacterBody2D
	add_child(player)

	input_manager.clear_mobile_state()
	await get_tree().process_frame
	await get_tree().physics_frame
	_assert_vector(input_manager, Vector2.ZERO, "released controls are idle")
	_assert_player_velocity(player, "released player controls")

	var combinations := [
		["up", "left"],
		["up", "right"],
		["down", "left"],
		["down", "right"],
		["up", "down"],
		["left", "right"],
	]
	for combination in combinations:
		var first: String = combination[0]
		var second: String = combination[1]
		input_manager.clear_mobile_state()
		input_manager.set_mobile_direction(StringName(first), true)
		await get_tree().process_frame
		await get_tree().physics_frame
		_assert_vector(input_manager, _direction_vector(first), "%s alone" % first)
		_assert_player_velocity(player, "%s alone" % first)
		input_manager.set_mobile_direction(StringName(second), true)
		await get_tree().process_frame
		await get_tree().physics_frame
		_assert_vector(input_manager, _direction_vector(second), "%s pressed after %s takes priority" % [second, first])
		_assert_player_velocity(player, "%s pressed after %s" % [second, first])
		input_manager.set_mobile_direction(StringName(second), false)
		await get_tree().process_frame
		await get_tree().physics_frame
		_assert_vector(input_manager, _direction_vector(first), "%s resumes when %s is released" % [first, second])
		_assert_player_velocity(player, "%s resumes after %s releases" % [first, second])
		input_manager.set_mobile_direction(StringName(first), false)
		await get_tree().process_frame
		await get_tree().physics_frame
		_assert_vector(input_manager, Vector2.ZERO, "both released returns to idle")
		_assert_player_velocity(player, "both released")

	# Rapid switching must update facing/movement to one cardinal axis each frame.
	for direction in ["left", "up", "right", "down", "up", "left"]:
		input_manager.clear_mobile_state()
		input_manager.set_mobile_direction(StringName(direction), true)
		await get_tree().process_frame
		await get_tree().physics_frame
		_assert_vector(input_manager, _direction_vector(direction), "rapid switch to %s" % direction)
		_assert_player_velocity(player, "rapid switch to %s" % direction)

	# Exercise the actual InputMap keyboard actions through synthetic held state.
	input_manager.clear_mobile_state()
	_set_key_action("ui_up", true)
	await get_tree().process_frame
	await get_tree().physics_frame
	_assert_vector(input_manager, Vector2.UP, "keyboard up is supported")
	_assert_player_velocity(player, "keyboard up")
	_set_key_action("ui_right", true)
	await get_tree().process_frame
	await get_tree().physics_frame
	_assert_vector(input_manager, Vector2.RIGHT, "newer keyboard direction takes priority")
	_assert_player_velocity(player, "newer keyboard direction")
	_set_key_action("ui_right", false)
	await get_tree().process_frame
	await get_tree().physics_frame
	_assert_vector(input_manager, Vector2.UP, "held keyboard direction resumes on release")
	_assert_player_velocity(player, "held keyboard direction after release")
	_set_key_action("ui_up", false)
	await get_tree().process_frame
	await get_tree().physics_frame
	_assert_vector(input_manager, Vector2.ZERO, "keyboard release returns to idle")
	_assert_player_velocity(player, "keyboard release")

	# Keyboard and multi-touch state share one priority order.
	input_manager.set_mobile_direction(&"down", true)
	await get_tree().process_frame
	await get_tree().physics_frame
	_assert_vector(input_manager, Vector2.DOWN, "mobile direction takes priority after keyboard input")
	_set_key_action("ui_left", true)
	await get_tree().process_frame
	await get_tree().physics_frame
	_assert_vector(input_manager, Vector2.LEFT, "later keyboard input takes priority over mobile input")
	_assert_player_velocity(player, "keyboard press while mobile control is held")
	_set_key_action("ui_left", false)
	await get_tree().process_frame
	await get_tree().physics_frame
	_assert_vector(input_manager, Vector2.DOWN, "mobile direction resumes after keyboard release")
	_assert_player_velocity(player, "mobile resume after keyboard release")
	input_manager.clear_mobile_state()
	player.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_assert_vector(input_manager, Vector2.ZERO, "mobile state cleanup leaves no movement")

	_finish()


func _set_key_action(action_name: String, pressed: bool) -> void:
	var action := StringName(action_name)
	if pressed:
		Input.action_press(action)
	else:
		Input.action_release(action)


func _direction_vector(direction: String) -> Vector2:
	match direction:
		"left":
			return Vector2.LEFT
		"right":
			return Vector2.RIGHT
		"up":
			return Vector2.UP
		"down":
			return Vector2.DOWN
	return Vector2.ZERO


func _assert_vector(input_manager: Node, expected: Vector2, label: String) -> void:
	var actual: Vector2 = input_manager.get_movement_vector()
	_expect(actual == expected, "%s returns %s, got %s" % [label, expected, actual])
	_expect(is_zero_approx(actual.x) or is_zero_approx(actual.y), "%s never moves diagonally" % label)
	_expect(actual.length() <= 1.0, "%s remains within unit movement speed" % label)


func _assert_player_velocity(player: CharacterBody2D, label: String) -> void:
	var actual: Vector2 = player.velocity
	_expect(is_zero_approx(actual.x) or is_zero_approx(actual.y), "%s player velocity is cardinal" % label)
	_expect(actual.length() <= float(player.get("move_speed")) + 0.001, "%s player velocity is not accelerated diagonally" % label)


func _expect(condition: bool, label: String) -> void:
	checks += 1
	if condition:
		print("PASS: " + label)
	else:
		failures += 1
		push_error("FAIL: " + label)


func _finish() -> void:
	print("CARDINAL_INPUT_REGRESSION " + JSON.stringify({"checks": checks, "failed": failures}))
	get_tree().quit(1 if failures > 0 else 0)
