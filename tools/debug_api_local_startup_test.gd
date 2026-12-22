extends SceneTree

const API_CONFIG_PATH := "res://Data/api_config.json"
const PRODUCTION_SMOKE_ENV := "THERESIANS_PRODUCTION_SMOKE_TEST"
const PRODUCTION_LOGIN_ENV := "THERESIANS_PRODUCTION_LOGIN_TEST"
const LOCAL_QA_ENV := "THERESIANS_QA_LOCAL"
const EXPECTED_DEVELOPMENT_URL := "http://localhost:5000"
const HttpApiScript := preload("res://scripts/http_api.gd")

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_expect(OS.is_debug_build(), "This acceptance test runs in a Godot debug build.")
	_expect(OS.get_environment(PRODUCTION_SMOKE_ENV).strip_edges().is_empty(), "Broad production smoke mode is not enabled.")
	_expect(OS.get_environment(PRODUCTION_LOGIN_ENV).strip_edges().is_empty(), "Login-only production mode is not enabled.")
	_expect(OS.get_environment(LOCAL_QA_ENV).strip_edges().is_empty(), "The explicit local-QA override is not masking ordinary startup.")
	var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(API_CONFIG_PATH))
	_expect(config is Dictionary, "The committed API config loads.")
	if not (config is Dictionary):
		_finish()
		return
	var http := HttpApiScript.new()
	get_root().add_child(http)
	_expect(not bool(http.get("production_login_test_mode")), "Ordinary debug startup does not enable login-only production mode.")
	_expect(not bool(http.get("production_qa_mode")), "Ordinary debug startup does not enable broad production QA.")
	_expect(String(http.call("get_resolved_api_base_url")) == EXPECTED_DEVELOPMENT_URL, "Ordinary debug startup resolves localhost as configured.")
	_expect(bool(http.get("local_qa_only")), "Ordinary debug startup keeps local-only request and sync protections.")
	_expect(not bool(http.call("is_production_login_profile_get_allowed", "/api/game/profile/check/12345678", true)), "Ordinary debug startup does not permit a deployed profile-check GET.")
	# This test validates startup selection only; it makes no HTTP request.
	_finish()


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if condition:
		return
	_failures.append(message)
	printerr("FAIL: " + message)


func _finish() -> void:
	if _failures.is_empty():
		print("DEBUG_API_LOCAL_STARTUP_TEST: PASS checks=%d http_requests=0" % _checks)
		quit(0)
		return
	printerr("DEBUG_API_LOCAL_STARTUP_TEST: FAIL checks=%d failures=%d http_requests=0" % [_checks, _failures.size()])
	quit(1)
