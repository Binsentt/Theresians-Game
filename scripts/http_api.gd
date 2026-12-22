extends Node

signal request_completed(status_code: int, result: Dictionary)
signal request_failed(error: String)

const DEFAULT_CONFIG_PATH := "res://Data/api_config.json"
const QA_LOCAL_PROFILE_PATH := "res://Data/api_config.qa_local.json"
const PRODUCTION_SMOKE_TEST_ENVIRONMENT := "THERESIANS_PRODUCTION_SMOKE_TEST"
const PRODUCTION_LOGIN_TEST_ENVIRONMENT := "THERESIANS_PRODUCTION_LOGIN_TEST"
const QA_LOCAL_ENVIRONMENT_VARIABLE := "THERESIANS_QA_LOCAL"
const DEFAULT_LOCAL_QA_URL := "http://127.0.0.1:5000"
const MAX_RETRY_AFTER_SECONDS := 3600
var base_url: String = ""
var default_timeout_ms: int = 10000
var production_qa_mode := false
var production_login_test_mode := false
var local_qa_only := false
var qa_local_profile_active := false
var android_qa_mode := false
var android_qa_config_valid := false
var android_qa_remote_writes_enabled := false
var android_qa_configuration_error := ""
var config_source_path := DEFAULT_CONFIG_PATH

func _ready() -> void:
	var cfg: Dictionary = {}
	android_qa_mode = OS.has_feature("android_qa")
	var debug_build := OS.is_debug_build()
	qa_local_profile_active = not android_qa_mode and is_local_qa_profile_requested()
	# Fail closed before config parsing: RemoteSync will isolate any debug outbox.
	local_qa_only = qa_local_profile_active or debug_build
	config_source_path = QA_LOCAL_PROFILE_PATH if qa_local_profile_active else DEFAULT_CONFIG_PATH
	if android_qa_mode:
		_apply_android_qa_profile({}, true)
		print("API MODE: ANDROID QA RETIRED — remote requests and writes disabled")
		print("API CONFIG SOURCE: retired android_qa feature")
		return
	var config_file := FileAccess.open(config_source_path, FileAccess.READ)
	if config_file:
		var text := config_file.get_as_text()
		config_file.close()
		var parsed_config = JSON.parse_string(text)
		if typeof(parsed_config) == TYPE_DICTIONARY:
			cfg = parsed_config
	if not cfg.is_empty():
		var production_smoke_test_enabled := is_production_qa_enabled(cfg, is_production_smoke_test_enabled())
		var production_login_test_requested := is_production_login_test_enabled()
		var local_qa_requested := qa_local_profile_active or is_local_qa_requested()
		# Login-only is the more restrictive opt-in and must win if both flags leak
		# into the launching shell from an older broad smoke-test session.
		production_login_test_mode = debug_build and production_login_test_requested and not local_qa_requested
		production_qa_mode = debug_build and production_smoke_test_enabled and not production_login_test_mode and not local_qa_requested
		local_qa_only = should_use_local_only_mode(debug_build, production_qa_mode, local_qa_requested)
		var configured_url := resolve_api_base_url(cfg, debug_build, production_smoke_test_enabled, local_qa_requested, production_login_test_mode)
		var requires_production_url := (not debug_build and not local_qa_requested) or ((production_smoke_test_enabled or production_login_test_mode) and not local_qa_requested)
		if local_qa_requested and not is_loopback_url(configured_url):
			base_url = ""
			local_qa_only = true
			push_error("QA_LOCAL_REMOTE_BLOCKED")
		elif _is_usable_base_url(configured_url, requires_production_url):
			base_url = configured_url.rstrip("/")
			if local_qa_requested:
				local_qa_only = true
		else:
			base_url = ""
			if local_qa_requested:
				push_error("QA_LOCAL_REMOTE_BLOCKED")
			else:
				push_warning("HttpApi: no usable API URL is configured for this build; remote API requests are disabled.")
		if debug_build:
			var mode_label := "PRODUCTION LOGIN TEST (PROFILE GET ONLY)" if production_login_test_mode else ("LOCAL QA ONLY" if local_qa_only else ("PRODUCTION QA" if production_qa_mode else "LOCAL DEVELOPMENT"))
			print("API MODE: " + mode_label + " — " + (base_url if base_url != "" else "disabled (invalid API URL)"))
			print("API CONFIG SOURCE: " + config_source_path)
			print("CANONICAL RUNTIME: pid=" + str(OS.get_process_id()) + " project=" + ProjectSettings.globalize_path("res://"))
		if cfg.has("timeout_ms"):
			default_timeout_ms = int(cfg.get("timeout_ms"))
	if cfg.is_empty() and debug_build:
		push_warning("HttpApi: API config is missing or invalid; debug requests are disabled and RemoteSync remains isolated.")

	# no persistent HTTPRequest node: create per-request nodes to avoid blocking and allow concurrency


func resolve_android_qa_profile(_config: Dictionary) -> Dictionary:
	return {
		"profile": "android_qa",
		"api_base_url": "",
		"config_valid": false,
		"remote_writes_enabled": false,
		"error": "ANDROID_QA_PROFILE_RETIRED",
	}


func _apply_android_qa_profile(_config: Dictionary, log_configuration_error: bool = false) -> Dictionary:
	android_qa_mode = true
	var profile := resolve_android_qa_profile(_config)
	android_qa_config_valid = bool(profile.get("config_valid", false))
	android_qa_remote_writes_enabled = bool(profile.get("remote_writes_enabled", false))
	android_qa_configuration_error = String(profile.get("error", ""))
	base_url = String(profile.get("api_base_url", ""))
	production_qa_mode = false
	local_qa_only = false
	if not android_qa_config_valid and log_configuration_error:
		push_error("ANDROID_QA_PROFILE_RETIRED: remote requests and writes are disabled.")
	return profile


func is_android_qa_mode() -> bool:
	return android_qa_mode


func is_android_qa_remote_writes_enabled() -> bool:
	return android_qa_mode and android_qa_config_valid and android_qa_remote_writes_enabled


func enable_local_qa_mode(local_url: String = DEFAULT_LOCAL_QA_URL) -> bool:
	var candidate := local_url.strip_edges().rstrip("/")
	if candidate.is_empty():
		candidate = DEFAULT_LOCAL_QA_URL
	if not is_loopback_url(candidate):
		push_error("QA_LOCAL_REMOTE_BLOCKED")
		return false
	local_qa_only = true
	production_qa_mode = false
	production_login_test_mode = false
	base_url = candidate
	print("API MODE: LOCAL QA ONLY — " + base_url)
	return true


func is_local_qa_mode() -> bool:
	return local_qa_only


func is_local_qa_profile_active() -> bool:
	return qa_local_profile_active and local_qa_only and not production_qa_mode


func is_local_qa_requested() -> bool:
	return OS.get_environment(QA_LOCAL_ENVIRONMENT_VARIABLE).strip_edges() == "1"


func is_local_qa_profile_requested() -> bool:
	if is_local_qa_requested():
		return true
	for argument in OS.get_cmdline_args():
		var normalized := String(argument).replace("\\", "/").to_lower()
		if (
			normalized.ends_with("/human_qa_launcher.tscn")
			or normalized.ends_with("/qa_local_runtime_contract_test.tscn")
			or normalized.ends_with("/question_pool_randomization_test.tscn")
			or normalized.ends_with("/question_provider_startup_context_test.tscn")
			or normalized.ends_with("/terms_startup_flow_test.tscn")
			or normalized.ends_with("/terms_acceptance_contract_test.tscn")
			or normalized.ends_with("/game_over_settings_identity_qa_test.tscn")
			or normalized.ends_with("/settings_ingame_regression_test.tscn")
			or normalized.ends_with("/settings_touch_hitbox_regression_test.tscn")
			or normalized.ends_with("/learning_cycle_save_test.tscn")
			or normalized.ends_with("/manual_save_snapshot_replay_test.tscn")
			or normalized.ends_with("/terms_policy_contract_test.tscn")
			or normalized.ends_with("/terms_runtime_layout_test.tscn")
			or normalized.ends_with("/leaderboard_numeric_display_regression_test.tscn")
			or normalized.ends_with("/game_leaderboard_contract_test.tscn")
			or normalized.ends_with("/leaderboard_multi_row_regression_test.tscn")
			or normalized.ends_with("/load_game_identity_gate_test.tscn")
			or normalized.ends_with("/telemetry_payload_resilience_test.tscn")
			or normalized.ends_with("/original_flow_ingestion_test.tscn")
			or normalized.ends_with("/quest_telemetry_contract_test.tscn")
			or normalized.ends_with("/final_game_flow_state_test.tscn")
			or normalized.ends_with("/final_story_continuation_qa_test.tscn")
			or normalized.ends_with("/map_audio_transition_regression_test.tscn")
			or normalized.ends_with("/question_set_traceability_test.tscn")
			or normalized.ends_with("/story_continuation_dialogue_test.tscn")
			or normalized.ends_with("/camera_door_exit_regression_test.tscn")
			or normalized.ends_with("/save_load_project_context_test.tscn")
			or normalized.ends_with("/production_polish_test.tscn")
			or normalized.ends_with("/remote_sync_pending_queue_test.tscn")
			or normalized.ends_with("/quest_presentation_dialogue_regression_test.tscn")
			or normalized.ends_with("/game_hud_runtime_test.tscn")
			or normalized.ends_with("/experience_progression_test.tscn")
			or normalized.ends_with("/gameplay_hud_preview_oakleaf.tscn")
			or normalized.ends_with("/gameplay_hud_preview_city.tscn")
			or normalized.ends_with("/gameplay_hud_preview_pinehill.tscn")
			or normalized.ends_with("/gameplay_hud_preview_ipad.tscn")
			or normalized.ends_with("/gameplay_hud_preview_16_9.tscn")
			or normalized.ends_with("/gameplay_hud_preview_18_9.tscn")
			or normalized.ends_with("/gameplay_hud_preview_19_5_9.tscn")
			or normalized.ends_with("/gameplay_hud_preview_20_9.tscn")
			or normalized.ends_with("/game_hud_playtime_label_test.tscn")
			or normalized.ends_with("/zip_map_restoration_test.tscn")
			or normalized.ends_with("/map_ui_presentation_test.tscn")
			or normalized.ends_with("/live_defect_contract_test.tscn")
			or normalized.ends_with("/session_ux_layout_test.tscn")
			or normalized.ends_with("/first_bandit_question_scope_test.tscn")
			or normalized.ends_with("/original_interaction_regression_test.tscn")
			or normalized.ends_with("/oakleaf_same_scene_availability_test.tscn")
			or normalized.ends_with("/oakleaf_bandit_routing_test.tscn")
			or normalized.ends_with("/oakleaf_path_and_npc_runtime_test.tscn")
			or normalized.ends_with("/oakleaf_progression_test.tscn")
			or normalized.ends_with("/city_school_interaction_test.tscn")
			or normalized.ends_with("/quest_timeline_progression_test.tscn")
			or normalized.ends_with("/settings_ingame_regression_test.tscn")
			or normalized.ends_with("/deepest_forest_pinehill_flow_test.tscn")
			or normalized.ends_with("/friendly_npc_world_route_test.tscn")
			or normalized.ends_with("/final_world_routing_test.tscn")
			or normalized.ends_with("/quiz_manager_network_retry_test.tscn")
			or normalized.ends_with("/remote_sync_reconnect_flush_test.tscn")
			or normalized.ends_with("/progress_commit_boundary_test.tscn")
			or normalized.ends_with("/new_game_login_contract_test.tscn")
			or normalized.ends_with("/load_game_identity_gate_test.tscn")
			or normalized.ends_with("/learning_cycle_save_test.tscn")
			or normalized.ends_with("/current_student_save_regression_test.tscn")
			or normalized.ends_with("/load_game_save_delete_test.tscn")
			or normalized.ends_with("/load_game_save_data_compatibility_test.tscn")
			or normalized.ends_with("/quiz_manager_loading_state_test.tscn")
			or normalized.ends_with("/new_game_slow_request_feedback_test.tscn")
			or normalized.ends_with("/oakleaf_encounter_data_integrity_test.tscn")
			or normalized.ends_with("/question_provider_prefetch_test.tscn")
			or normalized.ends_with("/teacher_interaction_range_test.tscn")
			or normalized.ends_with("/teacher_house_collision_trace.tscn")
			or normalized.ends_with("/oakleaf_story_runtime_test.tscn")
			or normalized.ends_with("/quiz_manager_loading_state_test.tscn")
		):
			return true
	return false


func get_resolved_api_base_url() -> String:
	return base_url


func resolve_api_base_url(
	config: Dictionary,
	is_debug_build: bool,
	production_smoke_test_enabled: bool,
	local_qa_requested: bool = false,
	production_login_test_enabled: bool = false
) -> String:
	if local_qa_requested:
		return String(config.get("api_base_url", config.get("development_url", DEFAULT_LOCAL_QA_URL))).strip_edges()
	if is_debug_build and production_login_test_enabled:
		return String(config.get("production_url", "")).strip_edges()
	return resolve_configured_base_url_for_environment(config, is_debug_build, production_smoke_test_enabled)


func resolve_configured_base_url(config: Dictionary, is_debug_build: bool) -> String:
	return resolve_configured_base_url_for_environment(config, is_debug_build, is_production_smoke_test_enabled())


func resolve_configured_base_url_for_environment(config: Dictionary, is_debug_build: bool, production_smoke_test_enabled: bool) -> String:
	var config_key := "production_url" if not is_debug_build or is_production_qa_enabled(config, production_smoke_test_enabled) else "development_url"
	return String(config.get(config_key, "")).strip_edges()


func is_production_qa_enabled(_config: Dictionary, environment_override: bool) -> bool:
	# Only the explicit process environment variable may authorize production QA.
	return environment_override


func should_use_local_only_mode(is_debug_build: bool, production_qa_enabled: bool, local_qa_requested: bool) -> bool:
	return local_qa_requested or (is_debug_build and not production_qa_enabled)


func is_production_smoke_test_enabled() -> bool:
	return OS.get_environment(PRODUCTION_SMOKE_TEST_ENVIRONMENT).strip_edges() == "1"


func is_production_login_test_enabled() -> bool:
	return OS.get_environment(PRODUCTION_LOGIN_TEST_ENVIRONMENT).strip_edges() == "1"


func _is_usable_base_url(value: String, requires_production_url: bool = false) -> bool:
	var url := value.strip_edges().to_lower()
	if not (url.begins_with("https://") or url.begins_with("http://")) or url.contains("example.com"):
		return false
	if requires_production_url:
		return url.begins_with("https://") and not url.contains("localhost") and not url.contains("127.0.0.1")
	return true


func is_loopback_url(value: String) -> bool:
	var parsed := value.strip_edges().to_lower()
	const SCHEME := "http://"
	if not parsed.begins_with(SCHEME):
		return false
	var authority := parsed.substr(SCHEME.length())
	var path_start := authority.find("/")
	if path_start >= 0:
		authority = authority.substr(0, path_start)
	var query_start := authority.find("?")
	if query_start >= 0:
		authority = authority.substr(0, query_start)
	if authority.is_empty() or authority.contains("@"): # no user-info in a QA endpoint
		return false
	var host := authority
	if host.begins_with("["):
		var closing_bracket := host.find("]")
		if closing_bracket < 0:
			return false
		host = host.substr(1, closing_bracket - 1)
	else:
		var port_separator := host.find(":")
		if port_separator >= 0:
			host = host.substr(0, port_separator)
	return host == "localhost" or host == "127.0.0.1" or host == "::1"

func _build_url(path: String, params: Dictionary = {}) -> String:
	var url := path.strip_edges()
	if url.begins_with("/"):
		url = url.substr(1, url.length())
	var full := get_resolved_api_base_url().rstrip("/") + "/" + url
	if not params.is_empty():
		var query := ""
		var keys := params.keys()
		for index in range(keys.size()):
			var key_text := String(keys[index])
			var value_text := String(params[keys[index]])
			if index > 0:
				query += "&"
			query += key_text.uri_encode() + "=" + value_text.uri_encode()
		full += "?" + query
	return full


func is_production_login_profile_get_allowed(path: String, is_get_request: bool) -> bool:
	if not production_login_test_mode or not is_get_request:
		return false
	const PROFILE_PREFIX := "/api/game/profile/check/"
	if not path.begins_with(PROFILE_PREFIX):
		return false
	var student_id := path.substr(PROFILE_PREFIX.length())
	if student_id.length() != 6 and student_id.length() != 8:
		return false
	for index in range(student_id.length()):
		var character_code := student_id.unicode_at(index)
		if character_code < 48 or character_code > 57:
			return false
	return true


func is_request_allowed(method: int, path: String) -> bool:
	if android_qa_mode or base_url.strip_edges().is_empty():
		return false
	if production_login_test_mode:
		return _is_usable_base_url(base_url, true) and method == HTTPClient.METHOD_GET and is_production_login_profile_get_allowed(path, true)
	if local_qa_only and not is_loopback_url(base_url):
		return false
	return true


func is_production_login_only_mode() -> bool:
	return production_login_test_mode


func _http_method_name(method: int) -> String:
	match method:
		HTTPClient.METHOD_GET: return "GET"
		HTTPClient.METHOD_POST: return "POST"
		HTTPClient.METHOD_PUT: return "PUT"
		HTTPClient.METHOD_PATCH: return "PATCH"
		HTTPClient.METHOD_DELETE: return "DELETE"
		_: return "OTHER"


func _safe_route_label(path: String) -> String:
	var normalized_path := path.trim_prefix("/").trim_suffix("/")
	if normalized_path == "api/playtime/start":
		return "/api/playtime/start"
	if normalized_path.begins_with("api/game/profile/check/"):
		return "/api/game/profile/check/{student_id}"
	return "/[other]"


func _log_blocked_request(method: int, path: String) -> void:
	print("HTTP REQUEST BLOCKED: method=%s route=%s" % [_http_method_name(method), _safe_route_label(path)])


func _qa_request_allowed(path: String = "", is_get_request: bool = false) -> bool:
	var method := HTTPClient.METHOD_GET if is_get_request else HTTPClient.METHOD_POST
	if is_request_allowed(method, path):
		return true
	_log_blocked_request(method, path)
	return false


func _create_request(timeout_ms: int = -1) -> HTTPRequest:
	var http := HTTPRequest.new()
	var resolved_timeout_ms := timeout_ms if timeout_ms > 0 else default_timeout_ms
	http.timeout = maxf(1.0, float(resolved_timeout_ms) / 1000.0)
	add_child(http)
	return http


func _dispatch_http_request(http: HTTPRequest, url: String, headers: Array, method: int, body: String) -> int:
	return http.request(url, PackedStringArray(headers), method, body)

func request_get(path: String, params: Dictionary = {}, timeout_ms: int = -1) -> Dictionary:
	if not _qa_request_allowed(path, true):
		return {"ok": false, "error": "Request blocked by active API safety policy."}
	var url := _build_url(path, params)
	var http := _create_request(timeout_ms)
	var trace_profile := production_qa_mode and path.trim_prefix("/").begins_with("api/game/profile/check/")
	if trace_profile:
		print("PROFILE CHECK REQUEST: pid=" + str(OS.get_process_id()) + " GET " + base_url + "/api/game/profile/check/[STUDENT]?parent_id=[PARENT]")
	var err := _dispatch_http_request(http, url, [], HTTPClient.METHOD_GET, "")
	if err != OK:
		if trace_profile:
			print("PROFILE CHECK START ERROR: pid=" + str(OS.get_process_id()) + " error_code=" + str(err))
		http.queue_free()
		return {"ok": false, "error": str(err)}
	var args = await http.request_completed
	# args: result, response_code, headers, body
	var response_code: int = int(args[1]) if args.size() > 1 else 0
	var response_headers: PackedStringArray = args[2] if args.size() > 2 else PackedStringArray()
	var raw_body = args[3] if args.size() > 3 else null
	var body_text := ""
	if raw_body != null:
		if typeof(raw_body) == TYPE_PACKED_BYTE_ARRAY:
			body_text = raw_body.get_string_from_utf8()
		elif typeof(raw_body) == TYPE_STRING:
			body_text = raw_body
	var parsed: Dictionary = {}
	if body_text != "":
		var parsed_body = JSON.parse_string(body_text)
		if typeof(parsed_body) == TYPE_DICTIONARY:
			parsed = parsed_body
	if trace_profile:
		var request_result := int(args[0]) if not args.is_empty() else -1
		print("PROFILE CHECK RESPONSE: pid=" + str(OS.get_process_id()) + " " + JSON.stringify(profile_check_diagnostic(request_result, response_code, parsed)))
	http.queue_free()
	return {
		"ok": true,
		"status": response_code,
		"body": parsed,
		"retry_after_seconds": _parse_retry_after_seconds(response_headers),
	}


func profile_check_diagnostic(result_code: int, response_code: int, response: Dictionary) -> Dictionary:
	# Deliberately exclude identifiers, canonical profile contents and free-form messages.
	return {
		"result": result_code,
		"http_status": response_code,
		"canonical_profile_present": response.get("canonical_profile") is Dictionary,
		"can_play": response.get("can_play", null),
		"should_block": response.get("should_block", null)
	}

func request_post(path: String, payload: Dictionary, timeout_ms: int = -1) -> Dictionary:
	if not _qa_request_allowed(path, false):
		return {"ok": false, "error": "Request blocked by active API safety policy."}
	var url := _build_url(path, {})
	var body := JSON.stringify(payload)
	var headers := ["Content-Type: application/json"]
	var http := _create_request(timeout_ms)
	var err := _dispatch_http_request(http, url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		http.queue_free()
		return {"ok": false, "error": str(err)}
	var args = await http.request_completed
	var response_code: int = int(args[1]) if args.size() > 1 else 0
	var response_headers: PackedStringArray = args[2] if args.size() > 2 else PackedStringArray()
	var raw_body = args[3] if args.size() > 3 else null
	var body_text := ""
	if raw_body != null:
		if typeof(raw_body) == TYPE_PACKED_BYTE_ARRAY:
			body_text = raw_body.get_string_from_utf8()
		elif typeof(raw_body) == TYPE_STRING:
			body_text = raw_body
	var parsed: Dictionary = {}
	if body_text != "":
		var parsed_body = JSON.parse_string(body_text)
		if typeof(parsed_body) == TYPE_DICTIONARY:
			parsed = parsed_body
	http.queue_free()
	return {
		"ok": true,
		"status": response_code,
		"body": parsed,
		"retry_after_seconds": _parse_retry_after_seconds(response_headers),
	}


func _parse_retry_after_seconds(headers: PackedStringArray) -> int:
	var retry_after_value := ""
	var retry_after_count := 0
	for header in headers:
		var separator := header.find(":")
		if separator <= 0:
			continue
		if header.substr(0, separator).strip_edges().to_lower() != "retry-after":
			continue
		retry_after_count += 1
		if retry_after_count > 1:
			return 0
		retry_after_value = header.substr(separator + 1).strip_edges()
	if retry_after_count != 1 or not retry_after_value.is_valid_int():
		return 0
	if retry_after_value.begins_with("-") or retry_after_value.begins_with("+"):
		return 0
	while retry_after_value.length() > 1 and retry_after_value.begins_with("0"):
		retry_after_value = retry_after_value.substr(1)
	if retry_after_value.length() > 4:
		return MAX_RETRY_AFTER_SECONDS
	return clampi(retry_after_value.to_int(), 0, MAX_RETRY_AFTER_SECONDS)
