extends RefCounted

const PACKAGE_ID := "com.theresiansquest.game"
const PINNED_SIGNER_SHA256 := "37359EDC6F244EFE542BEF773BE3B88CCD5D5D2C04E3AD2E42ECE5940FF84CE5"
const DOWNLOAD_PREFIX := "https://github.com/Binsentt/Theresians-Game/releases/download/"
const MAX_APK_BYTES := 250 * 1024 * 1024
const ALLOWED_MANIFEST_FIELDS: Array[String] = [
	"schema_version",
	"package_id",
	"version_code",
	"version_name",
	"minimum_supported_version_code",
	"signer_sha256",
	"sha256",
	"size_bytes",
	"download_url"
]


static func validate(
	manifest: Variant,
	installed_version_code: int,
	installed_package_id: String = PACKAGE_ID,
	installed_signer_sha256: String = PINNED_SIGNER_SHA256
) -> Dictionary:
	if not manifest is Dictionary:
		return _invalid("manifest_shape")
	for field_name in manifest.keys():
		if not ALLOWED_MANIFEST_FIELDS.has(String(field_name)):
			return _invalid("manifest_field")
	if _integer_value(manifest.get("schema_version")) != 1:
		return _invalid("manifest_schema")
	if typeof(manifest.get("package_id")) != TYPE_STRING or String(manifest.get("package_id")) != PACKAGE_ID or installed_package_id != PACKAGE_ID:
		return _invalid("package_mismatch")
	if _normalize_fingerprint(installed_signer_sha256) != PINNED_SIGNER_SHA256:
		return _invalid("installed_signer_mismatch")
	if _integer_value(manifest.get("version_code")) < 1:
		return _invalid("version_code")
	var version_code := _integer_value(manifest.get("version_code"))
	if version_code <= installed_version_code:
		return _invalid("not_newer")
	var minimum_supported_version := _integer_value(manifest.get("minimum_supported_version_code"))
	if minimum_supported_version < 1 or minimum_supported_version >= version_code:
		return _invalid("minimum_version")
	if installed_version_code < minimum_supported_version:
		return _invalid("manual_update_required")
	if typeof(manifest.get("version_name")) != TYPE_STRING:
		return _invalid("version_name")
	var version_name := String(manifest.get("version_name", "")).strip_edges()
	if version_name.is_empty() or version_name.length() > 48 or version_name.contains("\n"):
		return _invalid("version_name")
	if typeof(manifest.get("signer_sha256")) != TYPE_STRING:
		return _invalid("update_signer_mismatch")
	var signer := _normalize_fingerprint(String(manifest.get("signer_sha256", "")))
	if signer != PINNED_SIGNER_SHA256:
		return _invalid("update_signer_mismatch")
	if typeof(manifest.get("sha256")) != TYPE_STRING:
		return _invalid("apk_digest")
	var digest := String(manifest.get("sha256", "")).strip_edges().to_upper()
	if not _is_sha256(digest):
		return _invalid("apk_digest")
	var size_bytes := _integer_value(manifest.get("size_bytes"))
	if size_bytes < 1 or size_bytes > MAX_APK_BYTES:
		return _invalid("apk_size")
	if typeof(manifest.get("download_url")) != TYPE_STRING:
		return _invalid("download_url")
	var download_url := String(manifest.get("download_url", ""))
	if not _is_allowed_download_url(download_url):
		return _invalid("download_url")
	return {
		"valid": true,
		"reason": "",
		"manifest": {
			"schema_version": 1,
			"package_id": PACKAGE_ID,
			"version_code": version_code,
			"version_name": version_name,
			"minimum_supported_version_code": minimum_supported_version,
			"signer_sha256": signer,
			"sha256": digest,
			"size_bytes": size_bytes,
			"download_url": download_url
		}
	}


static func validate_downloaded_file(path: String, expected_size: int, expected_digest: String) -> Dictionary:
	if expected_size < 1 or expected_size > MAX_APK_BYTES:
		return _invalid("apk_size")
	var normalized_digest := expected_digest.strip_edges().to_upper()
	if not _is_sha256(normalized_digest):
		return _invalid("apk_digest")
	if not FileAccess.file_exists(path):
		return _invalid("apk_missing")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _invalid("apk_unreadable")
	if file.get_length() != expected_size:
		return _invalid("apk_size_mismatch")
	var hashing := HashingContext.new()
	if hashing.start(HashingContext.HASH_SHA256) != OK:
		return _invalid("apk_hash_unavailable")
	while not file.eof_reached():
		var chunk := file.get_buffer(64 * 1024)
		if chunk.is_empty():
			break
		if hashing.update(chunk) != OK:
			return _invalid("apk_hash_unavailable")
	var actual_digest := hashing.finish().hex_encode().to_upper()
	if actual_digest != normalized_digest:
		return _invalid("apk_digest_mismatch")
	return {"valid": true, "reason": "", "sha256": actual_digest, "size_bytes": expected_size}


static func _is_allowed_download_url(value: String) -> bool:
	if not value.begins_with(DOWNLOAD_PREFIX):
		return false
	if value.contains("?") or value.contains("#") or value.contains("%") or value.contains("\\"):
		return false
	if value.contains("@") or value.contains(" ") or value.contains("\t") or value.contains("\n"):
		return false
	var asset_path := value.substr(DOWNLOAD_PREFIX.length())
	if asset_path.is_empty() or not asset_path.ends_with(".apk") or asset_path.contains("//"):
		return false
	for path_part in asset_path.split("/"):
		if path_part.is_empty() or path_part == "." or path_part == "..":
			return false
	return true


static func _integer_value(value: Variant) -> int:
	if typeof(value) == TYPE_INT:
		return int(value)
	if typeof(value) == TYPE_FLOAT and is_equal_approx(float(value), float(int(value))):
		return int(value)
	return -1


static func _is_sha256(value: String) -> bool:
	if value.length() != 64:
		return false
	for character in value:
		if not (character >= "0" and character <= "9") and not (character >= "A" and character <= "F"):
			return false
	return true


static func _normalize_fingerprint(value: String) -> String:
	return value.replace(":", "").replace(" ", "").to_upper()


static func _invalid(reason: String) -> Dictionary:
	return {"valid": false, "reason": reason, "manifest": {}}
