extends Node2D

const HUD_SCENE := preload("res://ui/game_hud.tscn")
var _checks := 0
var _failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	if not HttpApi.is_local_qa_profile_active():
		get_tree().quit(1)
		return
	RemoteSync.enable_local_qa_mode()
	GameState.playtime_authorized = true
	GameState.current_lives = 3
	GameState.current_task_index = 2
	GameState.set_mode(GameState.GameMode.EXPLORATION)
	var hud := HUD_SCENE.instantiate()
	add_child(hud)
	await get_tree().process_frame
	var overlay := hud.get_node("GameOverOverlay") as Control
	_check(not overlay.visible, "Game Over overlay starts hidden")
	for attempt in range(GameState.MAX_ENCOUNTER_LOSSES):
		GameState.begin_encounter({
			"encounter_id": "qa-first-bandit-loss",
			"source_scene_path": scene_file_path,
			"source_position": Vector2(100, 100),
			"quest_checkpoint": 2,
			"escape_allowed": true,
		})
		if attempt == 0:
			GameState.lose_life(3)
			_check(not overlay.visible, "Final battle heart does not replace the world before battle cleanup")
		var result := GameState.record_encounter_loss()
		_check(bool(result.get("game_over", false)) == (attempt == GameState.MAX_ENCOUNTER_LOSSES - 1), "Terminal overlay follows the configured encounter loss count")
	await get_tree().process_frame
	_check(overlay.visible and get_tree().current_scene == self, "Terminal defeat keeps the world under the modal")
	_check((hud.get_node("GameOverOverlay/PanelContainer/VBoxContainer/Label") as Label).text == "GAME OVER", "The approved Game Over title is shown")
	_check((hud.get_node("GameOverOverlay/PanelContainer/VBoxContainer/Description") as Label).text == "You ran out of lives.", "The approved defeat message is shown")
	var button := hud.get_node("GameOverOverlay/PanelContainer/VBoxContainer/ReturnButton") as Button
	_check(button.visible and not button.disabled and button.text == "RETURN TO MAIN MENU", "The approved return action is touchable")
	var background := hud.get_node("GameOverOverlay/ColorRect") as ColorRect
	_check(background.color.a >= 0.6 and overlay.z_index > 0, "The gameplay background is dimmed behind the modal")
	for failure in _failures:
		push_error(failure)
	print("GAME_OVER_BATTLE_TRANSITION_TEST passed=%d failed=%d" % [_checks - _failures.size(), _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
