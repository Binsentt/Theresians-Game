extends Node

signal update_available(manifest: Dictionary)
signal update_failed(category: String)

const MANIFEST_URL := "https://github.com/Binsentt/Theresians-Game/releases/latest/download/android-update-manifest.json"
const MANIFEST_VALIDATOR := preload("res://scripts/android_update_manifest_validator.gd")
const PACKAGE_ID := "com.theresiansquest.game"
const SIGNER_SHA256 := "37359EDC6F244EFE542BEF773BE3B88CCD5D5D2C04E3AD2E42ECE5940FF84CE5"
const MAX_MANIFEST_BYTES := 64 * 1024
const REQUEST_TIMEOUT_SECONDS := 25.0
const DIALOG_SCRIPT := preload("res://ui/android_update_dialog.gd")

var _check_attempted := false
var _download_attempted := false
var _installed_version_code := -1
var _manifest: Dictionary = {}
var _bridge: Object
var _dialog: Control
var _dialog_layer: CanvasLayer
var _request: HTTPRequest
var _download_path := ""
var _download_complete := false
var _install_submitted := false
var _install_poll: Timer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func check_for_update() -> bool:
	if OS.get_name() != "Android" or _check_attempted:
		return false
	_check_attempted = true
	if not _remote_get_allowed_during_login_test("/android-update-manifest"):
		update_failed.emit("request_blocked_by_active_api_policy")
		return false
	if not Engine.has_singleton("TheresianAndroidUpdateBridge"):
		update_failed.emit("native_bridge_unavailable")
		return false
	_bridge = Engine.get_singleton("TheresianAndroidUpdateBridge")
	if String(_bridge.getInstalledPackageName()) != PACKAGE_ID:
		update_failed.emit("installed_package_mismatch")
		return false
	if _normalize_fingerprint(String(_bridge.getInstalledSignerSha256())) != SIGNER_SHA256:
		update_failed.emit("installed_signer_mismatch")
		return false
	_installed_version_code = int(_bridge.getInstalledVersionCode())
	if _installed_version_code < 1:
		update_failed.emit("installed_version_unavailable")
		return false
	_request = HTTPRequest.new()
	_request.name = "UpdateManifestRequest"
	_request.timeout = REQUEST_TIMEOUT_SECONDS
	_request.max_redirects = 5
	_request.body_size_limit = MAX_MANIFEST_BYTES
	_request.use_threads = true
	_request.set_tls_options(TLSOptions.client())
	add_child(_request)
	_request.request_completed.connect(_on_manifest_request_completed)
	var error := _request.request(MANIFEST_URL, ["Accept: application/json", "User-Agent: TheresiansQuest-Android-Updater"])
	if error != OK:
		_finish_request()
		update_failed.emit("manifest_request_start_failed")
		return false
	return true


func _on_manifest_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_finish_request()
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		update_failed.emit("manifest_network_error")
		return
	if body.is_empty() or body.size() > MAX_MANIFEST_BYTES:
		update_failed.emit("manifest_size_invalid")
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not parsed is Dictionary:
		update_failed.emit("manifest_parse_error")
		return
	var validation: Dictionary = MANIFEST_VALIDATOR.validate(
		parsed,
		_installed_version_code,
		String(_bridge.getInstalledPackageName()),
		String(_bridge.getInstalledSignerSha256())
	)
	if not bool(validation.get("valid", false)):
		update_failed.emit(String(validation.get("reason", "manifest_invalid")))
		return
	_manifest = validation["manifest"]
	update_available.emit(_manifest.duplicate(true))
	_show_update_dialog()


func _show_update_dialog() -> void:
	if is_instance_valid(_dialog_layer):
		return
	_dialog_layer = CanvasLayer.new()
	_dialog_layer.name = "AndroidUpdateDialogLayer"
	_dialog_layer.layer = 100
	get_tree().root.add_child(_dialog_layer)
	_dialog = DIALOG_SCRIPT.new() as Control
	_dialog.name = "AndroidUpdateDialog"
	_dialog_layer.add_child(_dialog)
	_dialog.configure(String(_manifest.get("version_name", "")), int(_manifest.get("size_bytes", 0)))
	_dialog.primary_action.connect(_on_dialog_primary_action)
	_dialog.later_pressed.connect(_close_dialog)
	_install_poll = Timer.new()
	_install_poll.wait_time = 0.5
	_install_poll.one_shot = false
	_install_poll.timeout.connect(_poll_install_status)
	add_child(_install_poll)


func _on_dialog_primary_action() -> void:
	if _download_complete:
		if bool(_bridge.canInstallPackages()):
			_request_install_or_permission()
		else:
			_open_install_permission_settings()
	else:
		_start_download()


func _start_download() -> void:
	if _download_attempted or _manifest.is_empty():
		return
	if not _remote_get_allowed_during_login_test("/android-update-apk"):
		update_failed.emit("request_blocked_by_active_api_policy")
		return
	_download_attempted = true
	var update_directory := String(_bridge.getUpdateDirectoryPath())
	if update_directory.is_empty() or DirAccess.make_dir_recursive_absolute(update_directory) != OK:
		_download_attempted = false
		_dialog.set_download_retry_ready("Unable to prepare private update storage. Tap to retry.")
		return
	_download_path = update_directory.path_join("quest-update.apk")
	var partial_path := update_directory.path_join("quest-update.apk.part")
	_remove_file_if_present(_download_path)
	_remove_file_if_present(partial_path)
	var request_node := HTTPRequest.new()
	request_node.name = "UpdateApkDownload"
	request_node.timeout = 120.0
	request_node.max_redirects = 8
	request_node.body_size_limit = int(_manifest.get("size_bytes", 0))
	request_node.download_file = partial_path
	request_node.use_threads = true
	request_node.set_tls_options(TLSOptions.client())
	add_child(request_node)
	_request = request_node
	_request.request_completed.connect(_on_apk_download_completed)
	_dialog.set_status("Downloading the signed update securely…")
	_dialog.set_primary_enabled(false)
	var error := _request.request(String(_manifest.get("download_url", "")), ["Accept: application/vnd.android.package-archive"])
	if error != OK:
		_finish_request()
		_remove_file_if_present(partial_path)
		_download_attempted = false
		_dialog.set_download_retry_ready("Download could not start. Tap to try again. No update was installed.")
		return
	_install_poll.start()


func _remote_get_allowed_during_login_test(safe_route: String) -> bool:
	var http_api := get_node_or_null("/root/HttpApi")
	var login_test_requested := (
		OS.is_debug_build()
		and OS.get_environment("THERESIANS_PRODUCTION_LOGIN_TEST").strip_edges() == "1"
		and OS.get_environment("THERESIANS_QA_LOCAL").strip_edges() != "1"
	)
	if http_api != null and http_api.has_method("is_production_login_only_mode"):
		login_test_requested = login_test_requested or bool(http_api.call("is_production_login_only_mode"))
	if login_test_requested:
		print("HTTP REQUEST BLOCKED: method=GET route=%s" % safe_route)
		return false
	return true


func _on_apk_download_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	var update_directory := String(_bridge.getUpdateDirectoryPath())
	var partial_path := update_directory.path_join("quest-update.apk.part")
	_finish_request()
	_install_poll.stop()
	if not is_instance_valid(_dialog):
		_remove_file_if_present(partial_path)
		return
	_dialog.set_primary_enabled(true)
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200 or not FileAccess.file_exists(partial_path):
		_remove_file_if_present(partial_path)
		_download_attempted = false
		_dialog.set_download_retry_ready("Download failed. Check your connection and tap to retry. No automatic retry was started.")
		return
	var integrity: Dictionary = MANIFEST_VALIDATOR.validate_downloaded_file(
		partial_path,
		int(_manifest.get("size_bytes", -1)),
		String(_manifest.get("sha256", ""))
	)
	if not bool(integrity.get("valid", false)):
		_remove_file_if_present(partial_path)
		_dialog.set_primary_enabled(false)
		var reason := String(integrity.get("reason", ""))
		var message := "Integrity verification failed. The downloaded file was removed."
		if reason == "apk_size_mismatch":
			message = "The downloaded file size did not match the release manifest. The file was removed."
		_dialog.set_status(message)
		return
	var rename_error := DirAccess.rename_absolute(partial_path, _download_path)
	if rename_error != OK:
		_remove_file_if_present(partial_path)
		_dialog.set_primary_enabled(false)
		_dialog.set_status("The verified update could not be prepared for installation.")
		return
	var native_result := String(_bridge.verifyApkMetadata(
		_download_path,
		PACKAGE_ID,
		int(_manifest.get("version_code", -1)),
		String(_manifest.get("signer_sha256", ""))
	))
	if native_result != "OK":
		_remove_file_if_present(_download_path)
		_dialog.set_primary_enabled(false)
		_dialog.set_status("Package, version, or signing-certificate verification failed. No installer was opened.")
		return
	_download_complete = true
	_dialog.set_download_ready(String(_manifest.get("version_name", "")))
	_request_install_or_permission(false)


func _request_install_or_permission(launch_install: bool = true) -> void:
	if not _download_complete or _install_submitted or not is_instance_valid(_dialog):
		return
	if not bool(_bridge.canInstallPackages()):
		_dialog.set_install_permission_required()
		return
	_dialog.set_install_ready()
	if not launch_install:
		return
	var native_result := String(_bridge.installVerifiedApk(
		_download_path,
		PACKAGE_ID,
		int(_manifest.get("version_code", -1)),
		String(_manifest.get("signer_sha256", ""))
	))
	if native_result == "INSTALL_PERMISSION_REQUIRED":
		_dialog.set_install_permission_required()
		return
	if native_result == "INSTALL_PREPARING":
		_install_submitted = true
		_dialog.set_primary_enabled(false)
		_dialog.set_status("Opening Android’s secure installer. Review and confirm there to update.")
		_install_poll.start()
	else:
		_dialog.set_status("Android declined the install request (%s). The current game remains installed." % native_result)


func _open_install_permission_settings() -> void:
	if _bridge.openInstallPermissionSettings():
		_dialog.set_status("Allow installs for Theresian’s Quest, then return and tap Install Update.")
	else:
		_dialog.set_status("Android’s install-permission settings could not be opened.")


func _poll_install_status() -> void:
	if not is_instance_valid(_dialog):
		_install_poll.stop()
		return
	if _request != null and _request.name == "UpdateApkDownload":
		var expected_size := int(_manifest.get("size_bytes", 0))
		var received := _request.get_downloaded_bytes()
		_dialog.set_progress(float(received) / float(expected_size) if expected_size > 0 else 0.0)
		return
	if _download_complete and _bridge != null:
		var status := String(_bridge.getInstallOperationStatus())
		if status == "PENDING_USER_ACTION" or status == "AWAITING_SYSTEM_CONFIRMATION":
			_dialog.set_status("Android’s installer is waiting for your confirmation. The update is not silent.")
		elif status == "INSTALLED":
			_install_poll.stop()
			_remove_file_if_present(_download_path)
			_dialog.set_status("Update installed. Android will reopen the updated game.")
		elif status == "INSTALLER_FAILED" or status == "CONFIRMATION_UNAVAILABLE":
			_install_poll.stop()
			_dialog.set_status("Android could not complete installation. Your current game and saved data are unchanged.")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and _download_complete and is_instance_valid(_dialog):
		if bool(_bridge.canInstallPackages()):
			_dialog.set_install_ready()
		else:
			_dialog.set_install_permission_required()


func _remove_file_if_present(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _finish_request() -> void:
	if is_instance_valid(_request):
		_request.queue_free()
	_request = null


func _close_dialog() -> void:
	if is_instance_valid(_install_poll):
		_install_poll.stop()
	if is_instance_valid(_request) and _request.name == "UpdateApkDownload":
		var update_directory := String(_bridge.getUpdateDirectoryPath())
		_request.cancel_request()
		_finish_request()
		_remove_file_if_present(update_directory.path_join("quest-update.apk.part"))
	if _download_complete and not _install_submitted:
		_remove_file_if_present(_download_path)
		_download_complete = false
	if is_instance_valid(_dialog_layer):
		_dialog_layer.queue_free()
	_dialog = null
	_dialog_layer = null


func _normalize_fingerprint(value: String) -> String:
	return value.replace(":", "").replace(" ", "").to_upper()
