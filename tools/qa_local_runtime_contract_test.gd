extends Node

var _checks: Array[Dictionary] = []

const QA_PROFILE_PATH := "res://Data/api_config.qa_local.json"
const CANONICAL_LOCAL_QA_URL := "http://127.0.0.1:5000"
const ISOLATED_QA_SINK_URL := "http://127.0.0.1:1"
const REAL_TERMS_APP_ACCEPTANCE_PATH := "user://terms_app_acceptance.json"
const RESULT_PATH := "user://qa_local_runtime_contract_test_result.json"

var _had_original_terms_app_acceptance := false
var _original_terms_app_acceptance := ""
var _terms_test_path := ""
var _terms_test_directory := ""


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	# The contract test starts Main Menu scenes but does not validate audio.
	# Disable the autoload's scene watcher and release its looped stream first.
	await _release_test_music()
	_capture_real_terms_app_acceptance_read_only()
	var http := get_node_or_null("/root/HttpApi")
	var remote := get_node_or_null("/root/RemoteSync")
	var game_state := get_node_or_null("/root/GameState")
	var http_source := FileAccess.get_file_as_string("res://scripts/http_api.gd")
	var remote_source := FileAccess.get_file_as_string("res://scripts/remote_sync.gd")
	var state_source := FileAccess.get_file_as_string("res://scripts/game_state.gd")
	var launcher_source := FileAccess.get_file_as_string("res://tools/human_qa_launcher.gd")
	var menu_source := FileAccess.get_file_as_string("res://scripts/main_menu_scene.gd")
	var save_delete_harness_source := FileAccess.get_file_as_string("res://tools/load_game_save_delete_test.gd")
	var export_presets_source := FileAccess.get_file_as_string("res://export_presets.cfg")
	var export_config := ConfigFile.new()
	var export_config_error := export_config.load("res://export_presets.cfg")
	var qa_profile: Variant = JSON.parse_string(FileAccess.get_file_as_string(QA_PROFILE_PATH)) if FileAccess.file_exists(QA_PROFILE_PATH) else null
	_expect(http != null, "HttpApi autoload is available")
	_expect(remote != null, "RemoteSync autoload is available")
	_expect(game_state != null, "GameState autoload is available")
	_expect(http_source.contains("resolve_api_base_url"), "HttpApi owns the centralized API resolver")
	_expect(http_source.contains("QA_LOCAL_REMOTE_BLOCKED"), "HttpApi reports a blocked non-loopback QA target")
	_expect(remote_source.contains("LOCAL_QA_PENDING_FILE") and remote_source.contains("environment_scope"), "RemoteSync isolates and tags local QA outbox data")
	_expect(state_source.contains("LOCAL_QA_SAVE_DIRECTORY") and state_source.contains("enable_local_qa_mode"), "GameState exposes a QA-local save namespace")
	_expect(save_delete_harness_source.contains("GameState.get_save_directory()") and save_delete_harness_source.contains("test_runs/load_game_save_delete_"), "Save/delete fixtures are rooted in a unique run-specific QA directory")
	_expect(not save_delete_harness_source.contains("user://saves"), "Save/delete fixtures never address the ordinary player save directory")
	_expect(save_delete_harness_source.contains("remove_absolute(_absolute_path(_run_directory))"), "Save/delete cleanup removes only its exact isolated run directory")
	_expect(launcher_source.contains("enable_local_qa_mode") and launcher_source.contains("loading_screen.tscn"), "The QA launcher enables the boundary before the game flow")
	_expect(menu_source.contains("get_node_or_null(\"VBoxContainer/TermsPrivacyButton\")"), "Main Menu resolves the Terms and Privacy review button at its real scene path")
	_expect(qa_profile is Dictionary, "A dedicated QA-local profile exists before runtime startup")
	if qa_profile is Dictionary:
		var qa_api_url := String(qa_profile.get("api_base_url", "")).strip_edges()
		_expect(http_source.contains("const DEFAULT_LOCAL_QA_URL := \"" + CANONICAL_LOCAL_QA_URL + "\""), "Canonical local-QA development backend remains on loopback port 5000")
		_expect(qa_api_url in [CANONICAL_LOCAL_QA_URL, ISOLATED_QA_SINK_URL], "QA-local profile uses the canonical port-5000 backend or the isolated closed-port sink")
		if http != null and http.has_method("is_loopback_url"):
			_expect(bool(http.call("is_loopback_url", qa_api_url)), "QA-local profile target must remain loopback-only")
		_expect(not qa_profile.has("production_qa_enabled"), "QA-local profile cannot configure production QA")
		_expect(qa_profile.get("qa_local_only", false) == true, "QA-local profile declares loopback-only operation")
	_expect(http_source.contains("QA_LOCAL_PROFILE_PATH"), "HttpApi recognizes the dedicated QA-local profile before autoload requests")
	_expect(http_source.contains("OS.has_feature(\"android_qa\")"), "Android QA is selected from the exported custom feature at startup")
	_expect(not export_presets_source.contains("name=\"Android QA\"") and not export_presets_source.contains("custom_features=\"android_qa\""), "The obsolete Android QA export preset is retired")
	_expect(export_presets_source.contains("name=\"Android Legacy (Retired)\"") and export_presets_source.contains("custom_features=\"android_qa_retired\""), "The retired preset cannot activate the old android_qa feature")
	_expect(export_config_error == OK, "Godot parses the configured export presets")
	if export_config_error == OK:
		_expect(String(export_config.get_value("preset.3", "name", "")) == "Android Legacy (Retired)", "Preset 3 is explicitly marked retired")
		_expect(not bool(export_config.get_value("preset.3", "runnable", true)), "The retired Android preset cannot be run")
	_expect(http_source.contains("leaderboard_numeric_display_regression_test.tscn"), "The focused leaderboard runtime test selects the QA-local profile before autoload requests")
	_expect(http_source.contains("game_leaderboard_contract_test.tscn"), "The game leaderboard contract test selects the QA-local profile before autoload requests")
	_expect(http_source.contains("leaderboard_multi_row_regression_test.tscn"), "The leaderboard refresh test selects the QA-local profile before autoload requests")
	_expect(http_source.contains("load_game_identity_gate_test.tscn"), "The Load Game identity regression selects the QA-local profile before autoload requests")
	_expect(http_source.contains("telemetry_payload_resilience_test.tscn"), "The telemetry regression selects the QA-local profile before autoload requests")
	_expect(http_source.contains("original_flow_ingestion_test.tscn"), "The result-outbox and save-flush test selects the QA-local profile before autoload requests")
	_expect(http_source.contains("settings_ingame_regression_test.tscn"), "The Settings input regression test selects the QA-local profile before autoload requests")
	_expect(http_source.contains("deepest_forest_pinehill_flow_test.tscn"), "The Forest/Pinehill runtime test selects the QA-local profile before autoload requests")
	if http != null and http.has_method("resolve_api_base_url"):
		var config := JSON.parse_string(FileAccess.get_file_as_string("res://Data/api_config.json")) as Dictionary
		_expect(not config.has("production_qa_enabled"), "Committed API config has no production QA enable flag")
		_expect(
			String(http.call("resolve_api_base_url", config, true, false, false)) == String(config.get("development_url", "")),
			"Ordinary debug sessions resolve to the local-development endpoint."
		)
		_expect(
			String(http.call("resolve_api_base_url", config, true, true, false)) == String(config.get("production_url", "")),
			"Explicit production smoke-test opt-in resolves to HTTPS production."
		)
		var local_candidate := String(http.call("resolve_api_base_url", config, true, false, true))
		_expect(local_candidate.begins_with("http://localhost") or local_candidate.begins_with("http://127.0.0.1"), "Local QA resolution returns loopback only")
		_expect(not bool(http.call("is_loopback_url", "http://127.0.0.1.evil")), "QA loopback validation rejects a lookalike host")
		_expect(not bool(http.call("is_loopback_url", "http://localhost.evil")), "QA loopback validation rejects a localhost lookalike host")
		_expect(not bool(http.call("enable_local_qa_mode", "https://theresiansquest.com")), "Production URL is rejected by the QA boundary")
		_expect(bool(http.call("enable_local_qa_mode", "http://127.0.0.1:5000")), "Loopback URL is accepted by the QA boundary")
		_expect(not bool(http.call("is_loopback_url", "http://theresiansquest.com")), "Public hosts remain blocked by the QA resolver")
		_expect(bool(http.get("local_qa_only")) and not bool(http.get("production_qa_mode")), "HttpApi enters local-only mode")
	if http != null:
		_expect(not FileAccess.file_exists("res://Data/api_config.android_qa.json"), "The deleted remote Android QA API profile is absent")
		_expect(http.has_method("resolve_android_qa_profile"), "HttpApi exposes a fail-closed Android QA profile resolver")
		if http.has_method("resolve_android_qa_profile"):
			var retired_profile: Dictionary = http.call("resolve_android_qa_profile", {"api_base_url": "https://theresiansquest.com"})
			_expect(not bool(retired_profile.get("config_valid", true)) and not bool(retired_profile.get("remote_writes_enabled", true)), "Retired Android QA disables remote writes")
			_expect(String(retired_profile.get("api_base_url", "")) == "" and String(retired_profile.get("error", "")) == "ANDROID_QA_PROFILE_RETIRED", "Retired Android QA has no endpoint and no production fallback")
			_expect(bool(http.call("resolve_api_base_url", JSON.parse_string(FileAccess.get_file_as_string(QA_PROFILE_PATH)), true, false, true).begins_with("http://127.0.0.1")), "Local test mode continues to select localhost independently")
		var api_probe = load("res://scripts/http_api.gd").new()
		var applied_qa_profile: Dictionary = api_probe.call("_apply_android_qa_profile", {"api_base_url": "https://theresiansquest.com"})
		_expect(not bool(applied_qa_profile.get("config_valid", true)) and bool(api_probe.get("android_qa_mode")) and String(api_probe.get("base_url")) == "", "Retired Android QA has no active endpoint")
		_expect(not bool(api_probe.call("_qa_request_allowed")), "HTTP request guard blocks production while Android QA mode is active")
		_expect(not bool(applied_qa_profile.get("remote_writes_enabled", true)), "Retired Android QA disables remote writes after startup profile application")
		api_probe.free()
	if remote != null and remote.has_method("enable_local_qa_mode"):
		remote.call("enable_local_qa_mode")
		_expect(bool(remote.get("local_qa_only")), "RemoteSync disables production writes in local QA")
		_expect(String(remote.get("_pending_file")).contains("local_qa"), "RemoteSync selects the local QA outbox")
	if remote != null:
		_expect(remote.has_method("configure_android_qa_mode"), "RemoteSync exposes an isolated Android QA outbox profile")
		if remote.has_method("configure_android_qa_mode"):
			remote.call("configure_android_qa_mode", true)
			_expect(bool(remote.get("android_qa_mode")) and not bool(remote.get("android_qa_remote_writes_enabled")), "Retired Android QA keeps remote writes disabled")
			_expect(bool(remote.call("_remote_writes_blocked")), "Retired Android QA blocks every RemoteSync write path")
			_expect(String(remote.get("_pending_file")).contains("android_qa"), "Android QA uses a separate outbox from production and local QA")
			_expect(String(remote.call("_current_environment_scope")) == "android_qa", "Android QA outbox entries are scoped to the QA backend")
	if game_state != null and game_state.has_method("enable_local_qa_mode"):
		game_state.call("enable_local_qa_mode")
		_expect(String(game_state.call("get_save_directory")).contains("qa_local"), "GameState selects the local QA save namespace")
	_terms_test_directory = "user://qa_test_artifacts/terms_startup_flow_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_terms_test_path = _terms_test_directory + "/acceptance.json"
	var absolute_terms_test_directory := ProjectSettings.globalize_path(_terms_test_directory)
	_expect(not DirAccess.dir_exists_absolute(absolute_terms_test_directory), "Terms startup QA uses a fresh isolated acceptance directory")
	if DirAccess.dir_exists_absolute(absolute_terms_test_directory):
		await _finish()
		return
	var directory_error := DirAccess.make_dir_recursive_absolute(absolute_terms_test_directory)
	_expect(directory_error == OK, "Terms startup QA creates only its isolated acceptance directory")
	if directory_error != OK:
		await _finish()
		return
	var acceptance_override_ready := game_state != null and game_state.has_method("set_terms_app_acceptance_path_for_qa") \
			and bool(game_state.call("set_terms_app_acceptance_path_for_qa", _terms_test_path))
	_expect(acceptance_override_ready, "Terms startup QA redirects persistence to its isolated acceptance file")
	if acceptance_override_ready:
		await _run_terms_startup_checks()
		game_state.call("reset_terms_app_acceptance_path_for_qa")
	_cleanup_isolated_terms_acceptance()
	_expect(_real_terms_app_acceptance_is_unchanged(), "The real Terms acceptance file remains unchanged throughout QA")
	await _finish()


func _run_terms_startup_checks() -> void:
	const MAIN_MENU_SCENE := preload("res://scenes/main_menu.tscn")
	var game_state := get_node_or_null("/root/GameState")
	if FileAccess.file_exists(_terms_test_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_terms_test_path))
	var fade_stub := ColorRect.new()
	fade_stub.name = "Fade"
	add_child(fade_stub)
	var menu_stub := VBoxContainer.new()
	menu_stub.name = "VBoxContainer"
	add_child(menu_stub)
	var menu := MAIN_MENU_SCENE.instantiate() as Control
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	await get_tree().process_frame
	await get_tree().process_frame
	var first_gate := menu.get_node_or_null("TermsGate") as Control
	var first_new_game := menu.get_node_or_null("VBoxContainer/NewGameBtn") as BaseButton
	var first_load_game := menu.get_node_or_null("VBoxContainer/LoadGameBtn") as BaseButton
	var first_options := menu.get_node_or_null("VBoxContainer/OptionBtn") as BaseButton
	var first_quit := menu.get_node_or_null("VBoxContainer/QuitBtn") as BaseButton
	var first_terms_privacy := menu.get_node_or_null("VBoxContainer/TermsPrivacyButton") as BaseButton
	var first_leaderboard := menu.get_node_or_null("LeaderboardButton") as BaseButton
	_expect(first_gate != null and first_gate.visible, "Terms gate blocks the first Main Menu startup")
	_expect(first_new_game != null and first_new_game.disabled, "New Game is disabled before first-launch acceptance")
	_expect(first_load_game != null and first_load_game.disabled, "Load Game is disabled before first-launch acceptance")
	_expect(first_options != null and first_options.disabled, "Options is disabled before first-launch acceptance")
	_expect(first_quit != null and first_quit.disabled, "Quit is disabled before first-launch acceptance")
	_expect(first_terms_privacy != null and not first_terms_privacy.disabled, "Terms and Privacy remains available so the agreement can be reviewed before acceptance")
	_expect(first_leaderboard != null and first_leaderboard.disabled, "Leaderboard is disabled before first-launch acceptance")
	var first_checkbox := first_gate.get_node_or_null("Panel/Margin/Content/AgreementRow/AgreementCheckBox") as CheckBox if first_gate != null else null
	var first_continue := first_gate.get_node_or_null("Panel/Margin/Content/Actions/ContinueButton") as Button if first_gate != null else null
	if first_checkbox != null and first_continue != null:
		first_checkbox.button_pressed = true
		await get_tree().process_frame
		first_continue.pressed.emit()
		await get_tree().process_frame
	_expect(first_terms_privacy != null and not first_terms_privacy.disabled, "Terms and Privacy review becomes available after acceptance")
	if first_terms_privacy != null:
		first_terms_privacy.pressed.emit()
		await get_tree().process_frame
		var review_gate := menu.get_node_or_null("TermsPrivacyReview") as Control
		var review_checkbox := review_gate.get_node_or_null("Panel/Margin/Content/AgreementRow/AgreementCheckBox") as CheckBox if review_gate != null else null
		var review_continue := review_gate.get_node_or_null("Panel/Margin/Content/Actions/ContinueButton") as Button if review_gate != null else null
		var review_close := review_gate.get_node_or_null("Panel/Margin/Content/Actions/CancelButton") as Button if review_gate != null else null
		_expect(review_gate != null and review_gate.visible, "Terms and Privacy opens in a readable review overlay")
		_expect(review_checkbox != null and not review_checkbox.visible and review_continue != null and not review_continue.visible, "Review mode does not request acceptance again")
		_expect(review_close != null and review_close.visible and review_close.text == "CLOSE", "Review mode provides a visible Close action")
		if review_close != null:
			review_close.pressed.emit()
			await get_tree().process_frame
	var second_menu := MAIN_MENU_SCENE.instantiate() as Control
	get_tree().root.add_child(second_menu)
	get_tree().current_scene = second_menu
	await get_tree().process_frame
	await get_tree().process_frame
	var second_gate := second_menu.get_node_or_null("TermsGate") as Control
	var second_new_game := second_menu.get_node_or_null("VBoxContainer/NewGameBtn") as BaseButton
	var second_options := second_menu.get_node_or_null("VBoxContainer/OptionBtn") as BaseButton
	var second_quit := second_menu.get_node_or_null("VBoxContainer/QuitBtn") as BaseButton
	_expect(second_gate == null or not second_gate.visible, "Accepted Terms do not reopen during the same game session")
	_expect(second_new_game != null and not second_new_game.disabled, "Same-session acceptance leaves New Game available")
	_expect(second_options != null and not second_options.disabled, "Same-session acceptance leaves Options available")
	_expect(second_quit != null and not second_quit.disabled, "Same-session acceptance leaves Quit available")
	if game_state != null and game_state.has_method("reset_terms_session_acceptance"):
		game_state.call("reset_terms_session_acceptance")
	var third_menu := MAIN_MENU_SCENE.instantiate() as Control
	get_tree().root.add_child(third_menu)
	get_tree().current_scene = third_menu
	await get_tree().process_frame
	await get_tree().process_frame
	var third_gate := third_menu.get_node_or_null("TermsGate") as Control
	var third_new_game := third_menu.get_node_or_null("VBoxContainer/NewGameBtn") as BaseButton
	_expect(third_gate == null or not third_gate.visible, "Persisted app Terms acceptance survives a fresh menu/session")
	_expect(third_new_game != null and not third_new_game.disabled, "Persisted app Terms acceptance keeps New Game available after restart")
	menu.queue_free()
	second_menu.queue_free()
	third_menu.queue_free()


func _capture_real_terms_app_acceptance_read_only() -> void:
	_had_original_terms_app_acceptance = FileAccess.file_exists(REAL_TERMS_APP_ACCEPTANCE_PATH)
	_original_terms_app_acceptance = FileAccess.get_file_as_string(REAL_TERMS_APP_ACCEPTANCE_PATH) if _had_original_terms_app_acceptance else ""


func _cleanup_isolated_terms_acceptance() -> void:
	if _terms_test_path.begins_with("user://qa_test_artifacts/terms_startup_flow_test_") \
			and FileAccess.file_exists(_terms_test_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_terms_test_path))
	var absolute_directory := ProjectSettings.globalize_path(_terms_test_directory)
	if _terms_test_directory.begins_with("user://qa_test_artifacts/terms_startup_flow_test_") \
			and DirAccess.dir_exists_absolute(absolute_directory):
		DirAccess.remove_absolute(absolute_directory)


func _real_terms_app_acceptance_is_unchanged() -> bool:
	if FileAccess.file_exists(REAL_TERMS_APP_ACCEPTANCE_PATH) != _had_original_terms_app_acceptance:
		return false
	if not _had_original_terms_app_acceptance:
		return true
	return FileAccess.get_file_as_string(REAL_TERMS_APP_ACCEPTANCE_PATH) == _original_terms_app_acceptance


func _expect(condition: bool, label: String) -> void:
	_checks.append({"name": label, "passed": condition})
	if not condition:
		push_error(label)


func _finish() -> void:
	var failed := 0
	for check in _checks:
		if not bool(check.get("passed", false)):
			failed += 1
	var result := {"passed": _checks.size() - failed, "failed": failed, "checks": _checks}
	var result_file := FileAccess.open(RESULT_PATH, FileAccess.WRITE)
	if result_file != null:
		result_file.store_string(JSON.stringify(result))
		result_file.close()
	print("QA_LOCAL_RUNTIME_CONTRACT_TEST " + JSON.stringify(result))
	await get_tree().create_timer(45.0).timeout
	await _release_test_music()
	get_tree().quit(0 if failed == 0 else 1)


func _release_test_music() -> void:
	var music_manager := get_node_or_null("/root/MusicManager")
	if music_manager == null:
		return
	music_manager.set_process(false)
	if music_manager.has_method("stop_music"):
		await music_manager.stop_music()
	var player := music_manager.get_node_or_null("BackgroundMusicPlayer") as AudioStreamPlayer
	if player != null and player.playing:
		player.stop()
	if player != null:
		player.stream = null
	await get_tree().process_frame
	await get_tree().process_frame
	# Allow the audio server to release its playback reference after stop().
	await get_tree().create_timer(0.25).timeout
