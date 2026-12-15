extends Node

const HUD_SCENE := preload("res://ui/game_hud.tscn")

var _failures: Array[String] = []
var _started_keys: Array[String] = []
var _finished_keys: Array[String] = []
var _checks := 0
var _manager: Node
var _hud: CanvasLayer
var _test_key := ""
var _entry_transition_observed := false
var _exit_transition_observed := false


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_manager = get_node_or_null("/root/QuestNotificationManager")
	_assert(_manager != null, "Shared notification manager is available in the gameplay runtime")
	if _manager == null:
		await _finish()
		return
	GameState.set_mode(GameState.GameMode.EXPLORATION)
	_assert(String(_manager.call("get_active_notification_key")) == "" and int(_manager.call("get_pending_notification_count")) == 0, "Test starts with an idle notification queue")
	if not _failures.is_empty():
		await _finish()
		return
	_hud = HUD_SCENE.instantiate() as CanvasLayer
	add_child(_hud)
	await get_tree().process_frame
	await get_tree().process_frame

	_manager.notification_started.connect(_on_notification_started)
	_manager.notification_finished.connect(_on_notification_finished)
	var hud_source := FileAccess.get_file_as_string("res://scripts/game_hud.gd")
	_assert(hud_source.contains("world-unlock:city-of-knowledge") and hud_source.contains("world-unlock:pinehill"), "Both world unlock events route through the deduplicated system-notification presentation")
	_test_key = "qa:world-unlock-animation:%d" % Time.get_ticks_usec()
	_manager.call("_enqueue_notification", {
		"kind": "system",
		"key": _test_key,
		"title": "WORLD UNLOCKED",
		"description": "Synthetic map transition test.",
		"accent": "gold",
		"duration": 0.8,
		"allow_when_blocked": true,
	})
	await _wait_for_started(1.5)
	var panel := _manager.get("_task_complete_panel") as Control
	var quest_guide := _hud.get_node_or_null("QuestGuide") as Control if _hud != null else null
	_assert(panel != null and panel.visible, "System notice appears in the existing gold notification panel")
	_assert(String(_manager.call("get_active_notification_key")) == _test_key, "World unlock notice retains its stable deduplication key")
	_assert(_entry_transition_observed, "System notice uses an active fade-and-lift entrance animation")
	_assert(quest_guide != null, "Gameplay HUD quest bar is present for notice placement")
	_manager.call("_enqueue_notification", {
		"kind": "system",
		"key": _test_key,
		"title": "WORLD UNLOCKED",
		"description": "Duplicate must be ignored.",
		"duration": 0.8,
	})
	_assert(int(_manager.call("get_pending_notification_count")) == 0, "Repeated unlock key does not enqueue a duplicate notification")
	_assert(panel != null and is_equal_approx(panel.modulate.a, 1.0), "Entrance transition settles at the original fully visible presentation")
	if panel != null:
		var viewport := get_viewport().get_visible_rect()
		_assert(viewport.encloses(panel.get_global_rect()), "Animated system notice stays inside the current gameplay viewport")
	if panel != null and quest_guide != null:
		_assert(not panel.get_global_rect().intersects(quest_guide.get_global_rect()), "Animated system notice does not overlap the quest bar")
		_assert(panel.position.y >= quest_guide.get_global_rect().end.y + 11.0, "System notice uses the safe gap below the quest bar")
	await get_tree().create_timer(0.55).timeout
	_assert(String(_manager.call("get_active_notification_key")) == _test_key and panel.visible, "Notice remains visible for its bounded display duration")
	await _wait_for_finished(2.0)
	await get_tree().process_frame
	_assert(_finished_keys.count(_test_key) == 1, "World unlock notice finishes once after its display interval")
	_assert(_exit_transition_observed, "System notice uses a brief fade-and-lift exit animation")
	_assert(String(_manager.call("get_active_notification_key")) == "" and not panel.visible, "Exit transition clears the active notice without leaving an overlay")
	await _finish()


func _process(_delta: float) -> void:
	if _manager == null or String(_manager.call("get_active_notification_key")) != _test_key:
		return
	var panel := _manager.get("_task_complete_panel") as Control
	var tween := _manager.get("_panel_transition_tween") as Tween
	if panel == null or tween == null or not tween.is_running():
		return
	if not _started_keys.has(_test_key) and panel.modulate.a < 0.99:
		_entry_transition_observed = true
	elif _started_keys.has(_test_key) and panel.modulate.a < 0.99:
		_exit_transition_observed = true


func _wait_for_started(timeout_seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(timeout_seconds * 1000.0)
	while not _started_keys.has(_test_key) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _wait_for_finished(timeout_seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(timeout_seconds * 1000.0)
	while not _finished_keys.has(_test_key) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _on_notification_started(event: Dictionary) -> void:
	_started_keys.append(String(event.get("key", "")))


func _on_notification_finished(event: Dictionary) -> void:
	_finished_keys.append(String(event.get("key", "")))


func _assert(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func _finish() -> void:
	var final_state := {}
	if _manager != null:
		var panel := _manager.get("_task_complete_panel") as Control
		final_state = {
			"active_key": String(_manager.call("get_active_notification_key")),
			"pending_count": int(_manager.call("get_pending_notification_count")),
			"panel_visible": panel.visible if panel != null else false,
			"panel_alpha": panel.modulate.a if panel != null else -1.0,
			"entry_transition_observed": _entry_transition_observed,
			"exit_transition_observed": _exit_transition_observed,
			"started_keys": _started_keys,
			"finished_keys": _finished_keys,
		}
	if is_instance_valid(_hud):
		_hud.queue_free()
		await get_tree().process_frame
	var result := {"passed": _checks - _failures.size(), "failed": _failures.size(), "failures": _failures, "final_state": final_state}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://qa_test_artifacts"))
	var result_path := "user://qa_test_artifacts/world_unlock_notification_%d.json" % Time.get_ticks_usec()
	var file := FileAccess.open(result_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(result, "\t"))
		file.close()
	if _failures.is_empty():
		print("WORLD_UNLOCK_NOTIFICATION_TEST: PASS (%d/%d)" % [_checks, _checks])
	else:
		for failure in _failures:
			push_error(failure)
		print("WORLD_UNLOCK_NOTIFICATION_TEST: FAIL (%d/%d passed)" % [_checks - _failures.size(), _checks])
	get_tree().quit(0 if _failures.is_empty() else 1)
