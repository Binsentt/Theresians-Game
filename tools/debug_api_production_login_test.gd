extends SceneTree

const API_CONFIG_PATH := "res://Data/api_config.json"
const PRODUCTION_LOGIN_ENV := "THERESIANS_PRODUCTION_LOGIN_TEST"
const PRODUCTION_SMOKE_ENV := "THERESIANS_PRODUCTION_SMOKE_TEST"
const EXPECTED_PRODUCTION_URL := "https://theresiansquest.com"
const HttpApiScript := preload("res://scripts/http_api.gd")
const DispatchProbeScript := preload("res://tools/test_http_api_dispatch_probe.gd")
const AndroidUpdateManagerScript := preload("res://scripts/android_update_manager.gd")

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_expect(OS.is_debug_build(), "This acceptance test runs in a Godot debug build.")
	_expect(OS.get_environment(PRODUCTION_LOGIN_ENV).strip_edges() == "1", "The login-only production opt-in is set for this process.")
	_expect(OS.get_environment(PRODUCTION_SMOKE_ENV).strip_edges() == "1", "The test includes a stale broad-smoke flag to verify login-only precedence.")
	var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(API_CONFIG_PATH))
	_expect(config is Dictionary, "The committed API config loads.")
	if not (config is Dictionary):
		_finish()
		return
	_expect(String(config.get("production_url", "")).strip_edges() == EXPECTED_PRODUCTION_URL, "The expected deployed HTTPS base is configured.")
	var http := get_root().get_node_or_null("HttpApi")
	if http == null:
		http = HttpApiScript.new()
		get_root().add_child(http)
	_expect(http != null, "HttpApi starts from the actual candidate script.")
	if http == null:
		_finish()
		return
	_expect(bool(http.get("production_login_test_mode")), "The actual HttpApi script instance entered login-only mode.")
	_expect(not bool(http.get("production_qa_mode")), "Login-only mode did not enable broad production QA.")
	_expect(String(http.call("get_resolved_api_base_url")) == EXPECTED_PRODUCTION_URL, "The actual debug HttpApi instance resolves the deployed HTTPS URL with no localhost fallback.")
	_expect(bool(http.get("local_qa_only")), "The debug outbox and remote writes remain isolated.")
	_expect(bool(http.call("should_use_local_only_mode", true, bool(http.get("production_qa_mode")), false)), "Production login testing retains debug local-only sync behavior.")
	_expect(bool(http.call("is_request_allowed", HTTPClient.METHOD_GET, "/api/game/profile/check/12345678")), "The existing eight-digit profile-check GET is the only permitted remote API request.")
	_expect(bool(http.call("is_request_allowed", HTTPClient.METHOD_GET, "/api/game/profile/check/123456")), "The existing six-digit profile-check GET remains permitted.")
	_expect(not bool(http.call("is_request_allowed", HTTPClient.METHOD_GET, "/api/game/questions")), "Other GET routes are denied.")
	_expect(not bool(http.call("is_request_allowed", HTTPClient.METHOD_GET, "/api/game/profile/check/12345678/")), "A trailing-slash variant is not the exact allowed route.")
	_expect(not bool(http.call("is_request_allowed", HTTPClient.METHOD_GET, "/api/game/profile/check/12345678?parent_id=123456")), "Query text cannot be smuggled into the route path.")
	_expect(not bool(http.call("is_request_allowed", HTTPClient.METHOD_GET, "/api/game/profile/check/not-an-id")), "Malformed profile paths are denied.")
	_expect(not bool(http.call("is_request_allowed", HTTPClient.METHOD_GET, "/api/game/profile/check/1234567")), "Unsupported student-ID lengths are denied.")
	_expect(not bool(http.call("is_request_allowed", HTTPClient.METHOD_POST, "/api/playtime/start")), "The playtime-start POST is denied by the shared request policy.")
	_expect(not bool(http.call("is_request_allowed", HTTPClient.METHOD_PUT, "/api/playtime/start")), "PUT is denied.")
	_expect(not bool(http.call("is_request_allowed", HTTPClient.METHOD_PATCH, "/api/playtime/start")), "PATCH is denied.")
	_expect(not bool(http.call("is_request_allowed", HTTPClient.METHOD_DELETE, "/api/playtime/start")), "DELETE is denied.")
	var probe := DispatchProbeScript.new()
	get_root().add_child(probe)
	var post_result: Dictionary = await probe.request_post("/api/playtime/start", {"synthetic_test": true})
	_expect(not bool(post_result.get("ok", true)), "The playtime-start POST is rejected.")
	_expect(int(probe.get("request_nodes_created")) == 0 and int(probe.get("dispatch_count")) == 0, "The blocked POST creates no HTTPRequest and reaches no transport dispatcher.")
	var other_get_result: Dictionary = await probe.request_get("/api/game/questions")
	_expect(not bool(other_get_result.get("ok", true)), "An unrelated GET request is rejected.")
	_expect(int(probe.get("request_nodes_created")) == 0 and int(probe.get("dispatch_count")) == 0, "The unrelated GET creates no HTTPRequest and reaches no transport dispatcher.")
	var route_variant_result: Dictionary = await probe.request_get("/api/game/profile/check/12345678/")
	_expect(not bool(route_variant_result.get("ok", true)), "A non-exact profile route variant is rejected.")
	_expect(int(probe.get("request_nodes_created")) == 0 and int(probe.get("dispatch_count")) == 0, "A non-exact profile route creates no HTTPRequest and reaches no transport dispatcher.")
	var profile_get_result: Dictionary = await probe.request_get("/api/game/profile/check/12345678", {"parent_id": "123456"})
	_expect(not bool(profile_get_result.get("ok", true)), "The test transport intercepts the allowed profile GET without making a network request.")
	_expect(int(probe.get("request_nodes_created")) == 1 and int(probe.get("dispatch_count")) == 1 and int(probe.get("last_method")) == HTTPClient.METHOD_GET, "Only the allowed profile GET reaches the injected transport dispatcher.")
	probe.queue_free()
	await process_frame
	var updater := AndroidUpdateManagerScript.new()
	get_root().add_child(updater)
	_expect(not bool(updater.call("_remote_get_allowed_during_login_test", "/android-update-manifest")), "The direct Android manifest GET is blocked in login-only mode.")
	_expect(not bool(updater.call("_remote_get_allowed_during_login_test", "/android-update-apk")), "The direct Android APK download GET is blocked in login-only mode.")
	updater.queue_free()
	var updater_source := FileAccess.get_file_as_string("res://scripts/android_update_manager.gd")
	var manifest_function_start := updater_source.find("func check_for_update()")
	var manifest_guard_index := updater_source.find("_remote_get_allowed_during_login_test(\"/android-update-manifest\")", manifest_function_start)
	var manifest_request_creation_index := updater_source.find("HTTPRequest.new()", manifest_function_start)
	var manifest_request_dispatch_index := updater_source.find("_request.request(MANIFEST_URL", manifest_function_start)
	_expect(
		manifest_function_start >= 0
			and manifest_guard_index > manifest_function_start
			and manifest_request_creation_index > manifest_guard_index
			and manifest_request_dispatch_index > manifest_request_creation_index,
		"The manifest GET safety gate returns before an HTTPRequest is created or dispatched."
	)
	var download_function_start := updater_source.find("func _start_download()")
	var download_guard_index := updater_source.find("_remote_get_allowed_during_login_test(\"/android-update-apk\")", download_function_start)
	var download_request_creation_index := updater_source.find("HTTPRequest.new()", download_function_start)
	var download_request_dispatch_index := updater_source.find("_request.request(String(_manifest.get(\"download_url\", \"\"))", download_function_start)
	_expect(
		download_function_start >= 0
			and download_guard_index > download_function_start
			and download_request_creation_index > download_guard_index
			and download_request_dispatch_index > download_request_creation_index,
		"The APK GET safety gate returns before an HTTPRequest is created or dispatched."
	)
	var new_game_source := FileAccess.get_file_as_string("res://scenes/texture_rect_2.gd")
	var new_game_guard_index := new_game_source.find("if login_only_active:")
	var new_game_block_index := new_game_source.find("HTTP REQUEST BLOCKED: method=POST route=/api/playtime/start")
	var new_game_guard_return_index := new_game_source.find("\t\treturn", new_game_block_index)
	var new_game_pending_index := new_game_source.find("_playtime_request_pending = true", new_game_block_index)
	var new_game_remote_call_index := new_game_source.find("RemoteSync.request_playtime_session")
	_expect(new_game_guard_index >= 0 and new_game_block_index > new_game_guard_index and new_game_guard_return_index > new_game_block_index and new_game_guard_return_index < new_game_remote_call_index and new_game_pending_index > new_game_block_index and new_game_remote_call_index > new_game_pending_index, "The New Game guard returns before pending state and the RemoteSync call.")
	_expect(not new_game_source.contains("NEW GAME PLAY REQUEST: method=POST route=/api/playtime/start"), "New Game no longer logs an attempted POST before the shared gate decides.")
	# This test validates routing and request authorization only; it makes no HTTP request.
	var api_probe: Node = HttpApiScript.new()
	_expect(api_probe.call("resolve_api_base_url", config, true, false, false, true) == EXPECTED_PRODUCTION_URL, "The login-only resolver does not fall back to the development URL.")
	var missing_production_config: Dictionary = config.duplicate(true)
	missing_production_config.erase("production_url")
	_expect(api_probe.call("resolve_api_base_url", missing_production_config, true, false, false, true) == "", "A missing production URL fails closed without a localhost fallback.")
	api_probe.free()
	_finish()


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if condition:
		return
	_failures.append(message)
	printerr("FAIL: " + message)


func _finish() -> void:
	if _failures.is_empty():
		print("DEBUG_API_PRODUCTION_LOGIN_TEST: PASS checks=%d blocked_transport_calls=0 actual_network_requests=0" % _checks)
		quit(0)
		return
	printerr("DEBUG_API_PRODUCTION_LOGIN_TEST: FAIL checks=%d failures=%d actual_network_requests=0" % [_checks, _failures.size()])
	quit(1)
