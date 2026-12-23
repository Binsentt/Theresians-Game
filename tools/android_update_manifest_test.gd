extends SceneTree

const Validator = preload("res://scripts/android_update_manifest_validator.gd")
const UpdateDialog = preload("res://ui/android_update_dialog.gd")
const SIGNER := "37359EDC6F244EFE542BEF773BE3B88CCD5D5D2C04E3AD2E42ECE5940FF84CE5"
const APK_HASH := "A1B2C3D4A1B2C3D4A1B2C3D4A1B2C3D4A1B2C3D4A1B2C3D4A1B2C3D4A1B2C3D4"
const APK_URL := "https://github.com/Binsentt/Theresians-Game/releases/download/v0.0.38-internal/TheresianQuest.apk"

var _failures := 0
var _checks := 0


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	_test("accepts newer update from the approved bootstrap version", _valid_manifest(), 36, true, "")
	_test("rejects unexpected manifest fields", _with("unexpected", "ignored"), 36, false, "manifest_field")
	_test("rejects wrong application package", _with("package_id", "com.other.game"), 36, false, "package_mismatch")
	_test("rejects a non-newer version", _valid_manifest(), 38, false, "not_newer")
	_test("rejects a release requiring a newer installed bootstrap", _with("minimum_supported_version_code", 37), 36, false, "manual_update_required")
	_test("rejects an impossible bootstrap compatibility range", _with("minimum_supported_version_code", 38), 36, false, "minimum_version")
	_test("rejects malformed SHA-256", _with("sha256", "not-a-digest"), 36, false, "apk_digest")
	_test("rejects an unpinned APK signer", _with("signer_sha256", "00".repeat(32)), 36, false, "update_signer_mismatch")
	_test("rejects a different installed signer", _valid_manifest(), 36, false, "installed_signer_mismatch", "com.theresiansquest.game", "00".repeat(32))
	_test("rejects an unapproved download host", _with("download_url", "https://example.invalid/update.apk"), 36, false, "download_url")
	_test("rejects URL credentials and query strings", _with("download_url", APK_URL + "?token=secret"), 36, false, "download_url")
	_test("rejects encoded or traversal URL paths", _with("download_url", "https://github.com/Binsentt/Theresians-Game/releases/download/../latest/update.apk"), 36, false, "download_url")
	_test("rejects non-HTTPS URLs", _with("download_url", APK_URL.replace("https://", "http://")), 36, false, "download_url")
	_test("rejects an oversized APK", _with("size_bytes", 251 * 1024 * 1024), 36, false, "apk_size")
	_test("rejects unknown manifest schema", _with("schema_version", 2), 36, false, "manifest_schema")
	_test("rejects a fractional version code", _with("version_code", 38.5), 36, false, "version_code")
	_test("rejects a control character in the version label", _with("version_name", "release\nmalicious"), 36, false, "version_name")
	_test("rejects missing manifest fields", {"schema_version": 1}, 36, false, "package_mismatch")
	_test("does not coerce a wrong installed package", _valid_manifest(), 36, false, "package_mismatch", "com.example.other", SIGNER)
	_test_download_integrity()
	await process_frame
	await _test_update_dialog()
	print("ANDROID_UPDATE_MANIFEST_TESTS=%d; FAILURES=%d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _valid_manifest() -> Dictionary:
	return {
		"schema_version": 1,
		"package_id": "com.theresiansquest.game",
		"version_code": 38,
		"version_name": "0.0.38-internal",
		"minimum_supported_version_code": 36,
		"signer_sha256": SIGNER,
		"sha256": APK_HASH,
		"size_bytes": 1024,
		"download_url": APK_URL
	}


func _with(key: String, value: Variant) -> Dictionary:
	var result := _valid_manifest()
	result[key] = value
	return result


func _test(
	name: String,
	manifest: Dictionary,
	installed: int,
	want_valid: bool,
	want_reason: String,
	package_id: String = "com.theresiansquest.game",
	signer: String = SIGNER
) -> void:
	_checks += 1
	var result := Validator.validate(manifest, installed, package_id, signer)
	if bool(result.get("valid", false)) != want_valid:
		_failures += 1
		push_error("FAIL: %s returned valid=%s reason=%s" % [name, result.get("valid"), result.get("reason")])
		return
	if not want_valid and String(result.get("reason", "")) != want_reason:
		_failures += 1
		push_error("FAIL: %s returned reason=%s, expected=%s" % [name, result.get("reason"), want_reason])
		return
	print("PASS: %s" % name)


func _test_download_integrity() -> void:
	var payload := "synthetic updater APK integrity fixture".to_utf8_buffer()
	var hashing := HashingContext.new()
	if hashing.start(HashingContext.HASH_SHA256) != OK or hashing.update(payload) != OK:
		_failures += 1
		push_error("FAIL: test fixture SHA-256 could not be prepared")
		return
	var digest := hashing.finish().hex_encode().to_upper()
	var path := OS.get_environment("ANDROID_UPDATER_TEST_FILE")
	if path.is_empty():
		_failures += 1
		push_error("FAIL: isolated integrity test path was not supplied")
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_failures += 1
		push_error("FAIL: test fixture could not be written")
		return
	file.store_buffer(payload)
	file.flush()
	file = null
	var valid := Validator.validate_downloaded_file(path, payload.size(), digest)
	_assert_integrity("accepts exact downloaded bytes and digest", bool(valid.get("valid", false)))
	var wrong_size := Validator.validate_downloaded_file(path, payload.size() + 1, digest)
	_assert_integrity("rejects a downloaded size mismatch", String(wrong_size.get("reason", "")) == "apk_size_mismatch")
	var wrong_digest := Validator.validate_downloaded_file(path, payload.size(), "00".repeat(32))
	_assert_integrity("rejects a downloaded hash mismatch", String(wrong_digest.get("reason", "")) == "apk_digest_mismatch")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var missing := Validator.validate_downloaded_file(path, payload.size(), digest)
	_assert_integrity("rejects a missing downloaded package", String(missing.get("reason", "")) == "apk_missing")


func _assert_integrity(name: String, passed: bool) -> void:
	_checks += 1
	if not passed:
		_failures += 1
		push_error("FAIL: %s" % name)
		return
	print("PASS: %s" % name)


func _test_update_dialog() -> void:
	var dialog := UpdateDialog.new() as Control
	root.add_child(dialog)
	await process_frame
	dialog.configure("0.0.37-internal", 1024 * 1024)
	_assert_dialog("loads the existing framed update dialog", dialog.find_child("ExistingGamePopupFrame", true, false) != null)
	_assert_dialog("shows explicit user-confirmed installation status", dialog._status.text.contains("confirm installation"))
	dialog.set_progress(0.5)
	_assert_dialog("updates download progress", is_equal_approx(dialog._progress.value, 50.0))
	dialog.set_download_ready("0.0.37-internal")
	_assert_dialog("switches to install only after verification", dialog._primary.text == "INSTALL UPDATE" and is_equal_approx(dialog._progress.value, 100.0))
	dialog.set_install_permission_required()
	_assert_dialog("shows Android's per-app installation permission step", dialog._primary.text == "ALLOW INSTALL")
	dialog.set_primary_enabled(false)
	_assert_dialog("allows duplicate actions to be disabled", dialog._primary.disabled)
	dialog.set_download_retry_ready("Download failed. Tap to retry.")
	_assert_dialog(
		"offers a user-triggered retry after a transient failure",
		dialog._primary.text == "RETRY DOWNLOAD" and not dialog._primary.disabled and dialog._status.text.contains("Tap to retry") and is_zero_approx(dialog._progress.value)
	)
	dialog.set_primary_enabled(false)
	_assert_dialog("allows retry action to be guarded while a download is active", dialog._primary.disabled)
	var original_size := root.size
	for viewport_size in [Vector2i(640, 360), Vector2i(800, 360), Vector2i(854, 480), Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = viewport_size
		await process_frame
		dialog._layout_for_viewport()
		await process_frame
		var panel_rect: Rect2 = dialog._panel.get_global_rect()
		_assert_dialog(
			"keeps update panel in landscape viewport %dx%d" % [viewport_size.x, viewport_size.y],
			panel_rect.position.x >= 0.0 and panel_rect.position.y >= 0.0 and panel_rect.end.x <= viewport_size.x and panel_rect.end.y <= viewport_size.y
		)
	root.size = original_size
	dialog.free()


func _assert_dialog(name: String, passed: bool) -> void:
	_checks += 1
	if not passed:
		_failures += 1
		push_error("FAIL: %s" % name)
		return
	print("PASS: %s" % name)
