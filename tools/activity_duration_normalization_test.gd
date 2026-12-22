extends Node

var _failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var http := get_node_or_null("/root/HttpApi")
	var remote := get_node_or_null("/root/RemoteSync")
	var game_state := get_node_or_null("/root/GameState")
	if http == null or remote == null or game_state == null:
		_failures.append("Canonical autoloads are required.")
		_finish()
		return
	http.enable_local_qa_mode("http://127.0.0.1:5000")
	remote.enable_local_qa_mode()
	game_state.enable_local_qa_mode()

	var invalid_object: Node = Node.new()
	var invalid_object_weakref: WeakRef = weakref(invalid_object)
	var cases := [
		{"label": "integer", "value": 15, "expected": 15},
		{"label": "zero", "value": 0, "expected": 0},
		{"label": "float", "value": 15.8, "expected": 15},
		{"label": "numeric string", "value": "15", "expected": 15},
		{"label": "empty string", "value": "", "expected": null},
		{"label": "null", "value": null, "expected": null},
		{"label": "missing", "missing": true, "expected": null},
		{"label": "dictionary", "value": {}, "expected": null},
		{"label": "array", "value": [], "expected": null},
		{"label": "object", "value": invalid_object, "expected": null},
	]
	for case in cases:
		var event := {
			"type": "task_completed",
			"key": "duration:%s" % case.label,
			"activity": {"activity_id": "tutorial", "activity_label": "Tutorial"},
		}
		if not bool(case.get("missing", false)):
			event["duration_seconds"] = case.get("value")
		var result: Dictionary = game_state.build_canonical_activity_event(event, 0, "task_completed")
		var actual: Variant = result.get("duration_seconds", null)
		_expect(actual == case.expected, "%s duration normalizes to %s, got %s" % [case.label, str(case.expected), str(actual)])
	invalid_object.free()
	_expect(invalid_object_weakref.get_ref() == null, "Object normalization fixture is freed after validation")

	var profile := {
		"student_id": "17000087",
		"parent_id": "170001",
		"player_name": "QA Duration",
		"grade_level": "Grade 1",
		"gender": "male",
	}
	game_state.start_new_game(profile, false)
	var completed: bool = bool(game_state.complete_tutorial_activity())
	_expect(completed, "Tutorial completion remains valid with local telemetry boundary enabled")
	_expect(game_state._tutorial_activity_completed, "Tutorial completion flag is committed before telemetry handling")
	_expect(game_state.current_quest == String(game_state.tasks[0].get("quest_text", "")), "Tutorial completion preserves the next playable quest state")
	_finish()


func _finish() -> void:
	_expect(await _wait_for_notifications_idle(8.0), "Quest notification timers finish before activity test shutdown")
	if _failures.is_empty():
		print("ACTIVITY_DURATION_NORMALIZATION_TEST {\"failed\":0,\"passed\":15}")
		await _wait_for_delayed_test_work(3.0)
		get_tree().quit(0)
		return
	for failure in _failures:
		push_error(failure)
	print("ACTIVITY_DURATION_NORMALIZATION_TEST {\"failed\":%d,\"passed\":%d}" % [_failures.size(), 15 - _failures.size()])
	await _wait_for_delayed_test_work(3.0)
	get_tree().quit(1)


func _wait_for_delayed_test_work(seconds: float) -> void:
	# A SceneTreeTimer retained by the awaiting test coroutine can still appear
	# in ObjectDB during immediate process shutdown. Own and free this drain timer
	# as a normal test node so cleanup is explicit on both pass and failure paths.
	var drain_timer := Timer.new()
	drain_timer.one_shot = true
	drain_timer.wait_time = seconds
	add_child(drain_timer)
	drain_timer.start()
	await drain_timer.timeout
	drain_timer.queue_free()
	await get_tree().process_frame


func _wait_for_notifications_idle(timeout_seconds: float) -> bool:
	var manager := get_node_or_null("/root/QuestNotificationManager")
	if manager == null:
		return true
	var deadline := Time.get_ticks_msec() + int(timeout_seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if String(manager.call("get_active_notification_key")) == "" \
				and int(manager.call("get_pending_notification_count")) == 0:
			await get_tree().process_frame
			if String(manager.call("get_active_notification_key")) == "" \
					and int(manager.call("get_pending_notification_count")) == 0:
				return true
		await get_tree().process_frame
	return false


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
