extends Node

const RemoteSyncScript := preload("res://scripts/remote_sync.gd")
const HttpApiScript := preload("res://scripts/http_api.gd")


class FakeHttpApi extends Node:
	var heartbeat_attempts := 0
	var heartbeat_responses: Array[Dictionary] = []
	var start_attempts := 0
	var start_responses: Array[Dictionary] = []
	var result_attempts := 0
	var result_event_ids: Array[String] = []
	var result_responses: Array[Dictionary] = []

	func request_post(path: String, payload: Dictionary) -> Dictionary:
		if path == "/api/playtime/start":
			start_attempts += 1
			await get_tree().create_timer(0.02).timeout
			if not start_responses.is_empty():
				return start_responses.pop_front()
			return {"ok": true, "status": 503, "body": {"code": "PRE026_RECOVERY_MAINTENANCE"}, "retry_after_seconds": 60}
		if path == "/api/playtime/heartbeat":
			heartbeat_attempts += 1
			await get_tree().create_timer(0.02).timeout
			if not heartbeat_responses.is_empty():
				return heartbeat_responses.pop_front()
			if heartbeat_attempts == 1:
				return {"ok": false, "status": 0, "body": {}, "error": "synthetic offline"}
			return {"ok": true, "status": 200, "body": {"can_play": true, "daily_limit_minutes": 60, "remaining_minutes": 60, "remaining_seconds": 3600}}
		if path == "/api/game/result":
			result_attempts += 1
			result_event_ids.append(String(payload.get("result_event_id", "")))
			await get_tree().create_timer(0.02).timeout
			if not result_responses.is_empty():
				return result_responses.pop_front()
			if result_attempts == 1:
				return {"ok": true, "status": 0, "body": {}}
			return {"ok": true, "status": 201, "body": {}}
		return {"ok": true, "status": 204, "body": {}}


var _checks: Array[Dictionary] = []
var _pending_file := ""
var _transport: FakeHttpApi
var _remote: Node
var _run_id := ""


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_run_id = "%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var http := get_node_or_null("/root/HttpApi")
	var remote_autoload := get_node_or_null("/root/RemoteSync")
	var state := get_node_or_null("/root/GameState")
	var loopback_mode_enabled := http != null and bool(http.call("enable_local_qa_mode", "http://127.0.0.1:5000"))
	var local_only := loopback_mode_enabled and bool(http.call("is_local_qa_mode")) \
			and String(http.get("base_url")) == "http://127.0.0.1:5000"
	_expect(local_only, "reconnect fixture forces a verified loopback-only API mode")
	if remote_autoload != null and remote_autoload.has_method("enable_local_qa_mode"):
		remote_autoload.call("enable_local_qa_mode")
	_expect(remote_autoload != null and bool(remote_autoload.get("local_qa_only")), "real RemoteSync autoload suppresses writes in this fixture")
	if not local_only or state == null:
		_finish()
		return

	state.call("enable_local_qa_mode")
	if http != null:
		http.free()
	_transport = FakeHttpApi.new()
	_transport.name = "HttpApi"
	get_tree().root.add_child(_transport)

	_pending_file = "user://qa_local_saves/remote_sync_reconnect_%s.json" % str(Time.get_ticks_usec())
	_remote = RemoteSyncScript.new()
	_remote.set("_pending_file", _pending_file)
	_remote.set("_current_playtime_session_id", 42)
	_remote.set("_current_playtime_session_credential", "synthetic-lease")
	_remote.set("_current_playtime_student_id", "98765432")
	_remote.set("_current_playtime_parent_id", "654321")
	_remote.set("_current_playtime_learning_cycle_version", 0)
	get_tree().root.add_child(_remote)

	state.set("student_id", "98765432")
	state.set("parent_id", "654321")
	state.set("learning_cycle_version", 0)
	state.set("playtime_authorized", true)
	var result_payload := {
		"student_id": "98765432",
		"parent_id": "654321",
		"learning_cycle_version": 0,
		"result_event_id": "qa-reconnect-result-001",
		"question_id": "synthetic-question-1",
		"score": 1,
		"total_items": 1,
	}
	_remote.call("_enqueue_pending_result", result_payload)
	_remote.call("_enqueue_pending_result", result_payload)
	var initial_queue: Array = _remote.call("_load_pending")
	_expect(initial_queue.size() == 1, "re-enqueueing the same result ID does not duplicate the local outbox item")

	await _remote.call("_refresh_playtime_lease")
	_expect(_transport.heartbeat_attempts == 1 and _transport.result_attempts == 0, "an offline heartbeat leaves results queued without sending them")
	_expect((_remote.call("_load_pending") as Array).size() == 1, "an offline heartbeat preserves the pending result")
	_expect(bool(_remote.call("_has_active_playtime_lease")) and bool(state.get("playtime_authorized")), "a temporary transport failure preserves the existing lease for reconnect")

	await _remote.call("_refresh_playtime_lease")
	await get_tree().create_timer(0.1).timeout
	_expect(_transport.heartbeat_attempts == 2 and _transport.result_attempts == 1, "a restored heartbeat resumes the pending result drain")
	_expect((_remote.call("_load_pending") as Array).size() == 1, "a failed replay remains queued for the next reconnect check")

	await _remote.call("_refresh_playtime_lease")
	await get_tree().create_timer(0.1).timeout
	_expect(_transport.result_attempts == 2 and _transport.result_event_ids == ["qa-reconnect-result-001", "qa-reconnect-result-001"], "retry reuses the same idempotent result identity")
	_expect((_remote.call("_load_pending") as Array).is_empty(), "a successful replay removes the acknowledged result from the outbox")
	await _assert_retry_after_honored()
	_finish()


func _assert_retry_after_honored() -> void:
	var api := HttpApiScript.new()
	_expect(int(api.call("_parse_retry_after_seconds", PackedStringArray([
		"Content-Type: application/json", "Retry-After: 60",
	]))) == 60, "Retry-After delta seconds are parsed")
	_expect(int(api.call("_parse_retry_after_seconds", PackedStringArray([
		"retry-after: 7",
	]))) == 7, "Retry-After header names are parsed case-insensitively")
	_expect(int(api.call("_parse_retry_after_seconds", PackedStringArray([
		"Retry-After: 60", "retry-after: 120",
	]))) == 0, "ambiguous duplicate Retry-After headers are ignored")
	_expect(int(api.call("_parse_retry_after_seconds", PackedStringArray([
		"Retry-After: invalid",
	]))) == 0, "invalid Retry-After values are ignored")
	_expect(int(api.call("_parse_retry_after_seconds", PackedStringArray([
		"Retry-After: 999999",
	]))) == 3600, "Retry-After delay is capped at one hour")
	api.free()

	var maintenance_result_id := "qa-pre026-pending-result-001"
	_remote.call("_enqueue_pending_result", {
		"student_id": "98765432",
		"parent_id": "654321",
		"learning_cycle_version": 0,
		"result_event_id": maintenance_result_id,
		"question_id": "synthetic-maintenance-question",
		"score": 1,
		"total_items": 1,
	})
	_expect(_queued_result_event_ids() == [maintenance_result_id], "synthetic pending save is queued before pre-026 maintenance")

	var heartbeat_retry_cases: Array[Dictionary] = [
		{"status": 429, "code": "API_RATE_LIMITED"},
	]
	for retry_case in heartbeat_retry_cases:
		var attempts_before := _transport.heartbeat_attempts
		var result_attempts_before := _transport.result_attempts
		_transport.heartbeat_responses = [
			{"ok": false, "status": int(retry_case.get("status", 0)), "body": {"code": String(retry_case.get("code", ""))}, "retry_after_seconds": 60},
		]
		await _remote.call("_refresh_playtime_lease")
		var retry_deadline := int(_remote.get("_playtime_heartbeat_retry_after_until_msec"))
		var retry_remaining_msec := retry_deadline - Time.get_ticks_msec()
		_expect(retry_remaining_msec > 59000 and retry_remaining_msec <= 60000 and bool(_remote.call("_has_active_playtime_lease")) and _queued_result_event_ids() == [maintenance_result_id], "429 heartbeat starts Retry-After cooldown and preserves the active lease and queued save")
		await _remote.call("_refresh_playtime_lease")
		_expect(_transport.heartbeat_attempts == attempts_before + 1 and _transport.result_attempts == result_attempts_before and _queued_result_event_ids() == [maintenance_result_id], "heartbeat cooldown suppresses retries and preserves the pending save after 429")
		_remote.set("_playtime_heartbeat_retry_after_until_msec", Time.get_ticks_msec() - 1)
		_remote.set("_playtime_heartbeat_elapsed", 0.0)

	var previous_attempts := _transport.heartbeat_attempts
	var previous_result_attempts := _transport.result_attempts
	var previous_result_event_count := _transport.result_event_ids.size()
	_transport.heartbeat_responses = [
		{"ok": true, "status": 503, "body": {"code": "PRE026_RECOVERY_MAINTENANCE"}, "retry_after_seconds": 60},
		{"ok": true, "status": 200, "body": {"can_play": true, "daily_limit_minutes": 60, "remaining_minutes": 60, "remaining_seconds": 3600}},
	]
	await _remote.call("_refresh_playtime_lease")
	var deadline := int(_remote.get("_playtime_heartbeat_retry_after_until_msec"))
	var remaining_msec := deadline - Time.get_ticks_msec()
	_expect(remaining_msec > 59000 and remaining_msec <= 60000, "maintenance response starts the server-specified heartbeat cooldown")
	_expect(bool(_remote.call("_has_active_playtime_lease")), "maintenance response keeps the current lease for a later retry")
	_expect(_transport.result_attempts == previous_result_attempts, "503 maintenance response does not send or acknowledge the pending save")
	_expect(_queued_result_event_ids() == [maintenance_result_id], "503 maintenance response preserves the same queued save")
	await _remote.call("_refresh_playtime_lease")
	_expect(_transport.heartbeat_attempts == previous_attempts + 1, "heartbeat is not retried during Retry-After")
	_expect(_transport.result_attempts == previous_result_attempts, "pending save is not retried before Retry-After expires")
	_expect(_queued_result_event_ids() == [maintenance_result_id], "pending save remains queued throughout the maintenance cooldown")
	_remote.set("_playtime_heartbeat_retry_after_until_msec", Time.get_ticks_msec() - 1)
	_remote.set("_playtime_heartbeat_elapsed", 0.0)
	await _remote.call("_refresh_playtime_lease")
	_expect(_transport.heartbeat_attempts == previous_attempts + 2, "heartbeat resumes after Retry-After expires")
	await get_tree().create_timer(0.1).timeout
	_expect(_transport.result_attempts == previous_result_attempts + 1, "recovered heartbeat flushes the pending save exactly once")
	_expect(_transport.result_event_ids.slice(previous_result_event_count) == [maintenance_result_id], "recovery sends the same queued event idempotency key")
	_expect(_queued_result_event_ids().is_empty(), "successful recovery response acknowledges and removes the pending save")
	await _assert_retry_after_honored_for_pending_session_start()


func _assert_retry_after_honored_for_pending_session_start() -> void:
	var previous_start_attempts := _transport.start_attempts
	var result_id := "qa-pre026-session-start-pending-result-001"
	_remote.call("_invalidate_playtime_lease")
	_remote.call("_enqueue_pending_result", {
		"student_id": "98765432",
		"parent_id": "654321",
		"learning_cycle_version": 0,
		"result_event_id": result_id,
		"question_id": "synthetic-session-start-question",
		"score": 1,
		"total_items": 1,
	})
	_transport.start_responses = [
		{"ok": true, "status": 503, "body": {"code": "PRE026_RECOVERY_MAINTENANCE"}, "retry_after_seconds": 60},
	]
	await _remote.call("_flush_pending")
	var deadline := int(_remote.get("_playtime_heartbeat_retry_after_until_msec"))
	var remaining_msec := deadline - Time.get_ticks_msec()
	_expect(remaining_msec > 59000 and remaining_msec <= 60000, "maintenance Retry-After on playtime start starts the cooldown")
	_expect(_queued_result_event_ids() == [result_id], "maintenance playtime-start response preserves the pending save")
	await _remote.call("_flush_pending")
	_expect(_transport.start_attempts == previous_start_attempts + 1, "pending flush does not retry playtime start before Retry-After expires")
	_expect(_queued_result_event_ids() == [result_id], "pending save remains queued during playtime-start cooldown")

	var previous_result_attempts := _transport.result_attempts
	_remote.set("_current_playtime_session_id", 97003)
	_remote.set("_current_playtime_session_credential", "qa-only-recovered-lease")
	_remote.set("_current_playtime_student_id", GameState.safe_text_value(GameState.student_id))
	_remote.set("_current_playtime_parent_id", GameState.safe_text_value(GameState.parent_id))
	_remote.set("_current_playtime_learning_cycle_version", int(GameState.learning_cycle_version))
	_remote.set("_playtime_heartbeat_elapsed", 0.0)
	_remote.set("_playtime_heartbeat_retry_after_until_msec", Time.get_ticks_msec() - 1)
	_transport.result_responses = [
		{"ok": true, "status": 503, "body": {"code": "PRE026_RECOVERY_MAINTENANCE"}, "retry_after_seconds": 60},
	]
	await _remote.call("_flush_pending")
	deadline = int(_remote.get("_playtime_heartbeat_retry_after_until_msec"))
	remaining_msec = deadline - Time.get_ticks_msec()
	_expect(remaining_msec > 59000 and remaining_msec <= 60000, "maintenance Retry-After on a queued result starts the cooldown")
	_expect(_transport.result_attempts == previous_result_attempts + 1, "queued result is attempted once before the cooldown")
	_expect(_queued_result_event_ids() == [result_id], "503 pending result remains queued without acknowledgement")
	await _remote.call("_flush_pending")
	_expect(_transport.result_attempts == previous_result_attempts + 1, "pending flush does not resend a result before Retry-After expires")
	_expect(_queued_result_event_ids() == [result_id], "pending result remains queued during its Retry-After cooldown")


func _queued_result_event_ids() -> Array[String]:
	var result_ids: Array[String] = []
	var pending: Variant = _remote.call("_load_pending")
	if not (pending is Array):
		return result_ids
	for item: Variant in pending:
		if not (item is Dictionary) or String(item.get("kind", "")) != "result":
			continue
		var payload: Variant = item.get("payload", {})
		if payload is Dictionary:
			result_ids.append(String(payload.get("result_event_id", "")))
	return result_ids


func _expect(condition: bool, label: String) -> void:
	_checks.append({"name": label, "passed": condition})
	if not condition:
		push_error(label)


func _finish() -> void:
	var failed := _checks.filter(func(check: Dictionary) -> bool: return not bool(check.get("passed", false))).size()
	var report := {
		"passed": _checks.size() - failed,
		"failed": failed,
		"checks": _checks,
		"qa_local_only": true,
		"production_writes": 0,
	}
	var report_file := FileAccess.open("user://qa_local_saves/remote_sync_reconnect_%s.json" % _run_id, FileAccess.WRITE)
	if report_file != null:
		report_file.store_string(JSON.stringify(report, "\t"))
		report_file.close()
	print("REMOTE_SYNC_RECONNECT_FLUSH_TEST " + JSON.stringify({"passed": _checks.size() - failed, "failed": failed, "checks": _checks}))
	if not _pending_file.is_empty():
		var path := ProjectSettings.globalize_path(_pending_file)
		if FileAccess.file_exists(_pending_file):
			DirAccess.remove_absolute(path)
	await get_tree().create_timer(20.0).timeout
	get_tree().quit(0 if failed == 0 else 1)
