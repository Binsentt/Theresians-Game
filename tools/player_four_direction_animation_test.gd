extends Node2D

const MALE := preload("res://player/player_male.tscn")
const FEMALE := preload("res://player/player_female.tscn")
var _checks := 0
var _failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	if not HttpApi.is_local_qa_profile_active():
		get_tree().quit(1)
		return
	for fixture in [{"name": "male", "scene": MALE}, {"name": "female", "scene": FEMALE}]:
		var player := (fixture["scene"] as PackedScene).instantiate() as CharacterBody2D
		add_child(player)
		var sprite := player.get_node("AnimatedSprite2D") as AnimatedSprite2D
		for direction in ["up", "down", "left", "right"]:
			player.call("set_facing_direction", direction)
			player.call("_update_animation", Vector2.UP if direction == "up" else Vector2.DOWN if direction == "down" else Vector2.LEFT if direction == "left" else Vector2.RIGHT)
			_check(String(sprite.animation) == "walk_%s" % direction, "%s %s input uses the authored cardinal walk" % [fixture["name"], direction])
			player.call("_update_animation", Vector2.ZERO)
			_check(String(sprite.animation) == "idle_%s" % direction, "%s %s release uses the matching idle" % [fixture["name"], direction])
		player.call("set_facing_direction", "up")
		player.call("_update_animation", Vector2(1, -1))
		_check(String(sprite.animation) == "walk_up", "%s diagonal physics chooses an authored cardinal animation" % fixture["name"])
		for animation_name in sprite.sprite_frames.get_animation_names():
			_check(not String(animation_name).contains("diagonal"), "%s has no diagonal animation resource" % fixture["name"])
		player.queue_free()
		await get_tree().process_frame
	for failure in _failures:
		push_error(failure)
	print("PLAYER_FOUR_DIRECTION_ANIMATION_TEST passed=%d failed=%d" % [_checks - _failures.size(), _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
