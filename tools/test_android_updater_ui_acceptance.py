import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.android_updater_ui_acceptance import (
    AcceptanceError,
    SAVE_ID,
    build_fixture,
    matching_line,
    normalize_text,
    parse_version_code,
    validate_manifest,
    verify_public_manifest_binding,
)


SIGNER = "37359EDC6F244EFE542BEF773BE3B88CCD5D5D2C04E3AD2E42ECE5940FF84CE5"


class UpdaterUiHarnessUnitTests(unittest.TestCase):
    def test_normalizes_pixel_font_punctuation(self):
        self.assertEqual(normalize_text("Android’s Secure Installer!"), "ANDROID S SECURE INSTALLER")

    def test_matches_ui_text_without_dumping_all_ocr(self):
        self.assertEqual(matching_line(["UPDATE AVAILABLE", "LATER"], "update available"), "UPDATE AVAILABLE")
        self.assertIsNone(matching_line(["LATER"], "update available"))

    def test_parses_installed_version(self):
        self.assertEqual(parse_version_code("versionCode=41 minSdk=24 targetSdk=35"), 41)

    def test_rejects_missing_installed_version(self):
        with self.assertRaises(AcceptanceError):
            parse_version_code("package dump unavailable")

    def test_synthetic_fixture_isolated(self):
        fixture = build_fixture()
        self.assertEqual(SAVE_ID, "999999")
        self.assertEqual(fixture["student_id"], SAVE_ID)
        self.assertTrue(fixture["device_installation_id"].startswith("qa-update-emulator-only"))
        self.assertNotIn("password", fixture)
        self.assertNotIn("api_key", fixture)

    def test_public_manifest_bytes_must_match_verified_build_artifact(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest = Path(directory) / "android-update-manifest.json"
            manifest.write_text('{"version_code":41}', encoding="utf-8")
            digest = hashlib.sha256(manifest.read_bytes()).hexdigest().upper()
            verify_public_manifest_binding(manifest, digest)
            with self.assertRaises(AcceptanceError):
                verify_public_manifest_binding(manifest, "0" * 64)

    def test_manifest_must_bind_tag_version_signer_size_and_hash(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = Path(directory) / "TheresiansQuest-Android-Internal-41.apk"
            payload = b"synthetic test APK bytes"
            apk.write_bytes(payload)
            manifest = {
                "package_id": "com.theresiansquest.game",
                "version_code": 41,
                "minimum_supported_version_code": 36,
                "signer_sha256": SIGNER,
                "sha256": hashlib.sha256(payload).hexdigest().upper(),
                "size_bytes": len(payload),
                "download_url": "https://github.com/Binsentt/Theresians-Game/releases/download/android-v0.0.41-internal/TheresiansQuest-Android-Internal-41.apk",
            }
            manifest_path = Path(directory) / "android-update-manifest.json"
            manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
            self.assertEqual(validate_manifest(manifest_path, apk, "android-v0.0.41-internal")["version_code"], 41)
            manifest["download_url"] = "https://example.invalid/update.apk"
            manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
            with self.assertRaises(AcceptanceError):
                validate_manifest(manifest_path, apk, "android-v0.0.41-internal")


if __name__ == "__main__":
    unittest.main()
