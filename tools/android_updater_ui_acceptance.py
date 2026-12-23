#!/usr/bin/env python3
"""Virtual-device UI acceptance for the shipped Godot Android updater.

The test has no login or backend calls. A synthetic save-shaped file is placed
in a disposable emulator's app-private saves directory and hashed before and
after the in-game update. The harness never prints OCR text or app contents.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
import time
from pathlib import Path
from typing import Iterable

PACKAGE_ID = "com.theresiansquest.game"
SIGNER_SHA256 = "37359EDC6F244EFE542BEF773BE3B88CCD5D5D2C04E3AD2E42ECE5940FF84CE5"
APK_PATTERN = re.compile(r"package: name='([^']+)' versionCode='([0-9]+)'")
SAVE_ID = "999999"
SAVE_PATH = f"/data/user/0/{PACKAGE_ID}/files/saves/save_{SAVE_ID}_current.json"


class AcceptanceError(RuntimeError):
    pass


def normalize_text(value: str) -> str:
    return re.sub(r"[^A-Z0-9]+", " ", value.upper()).strip()


def matching_line(lines: Iterable[str], phrase: str) -> str | None:
    expected = normalize_text(phrase)
    return next((line for line in lines if expected in normalize_text(line)), None)


def parse_version_code(dumpsys: str) -> int:
    match = re.search(r"\bversionCode=(\d+)", dumpsys)
    if not match:
        raise AcceptanceError("installed_version_unavailable")
    return int(match.group(1))


def hash_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest().upper()


def command(args: list[str], check: bool = True, timeout: int = 45) -> str:
    result = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    if check and result.returncode:
        raise AcceptanceError(f"command_failed:{Path(args[0]).name}:{result.returncode}")
    return result.stdout.strip()


def load_build_report(folder: Path) -> tuple[Path, dict[str, str]]:
    reports = list(folder.glob("build-report.txt"))
    apks = list(folder.glob("*.apk"))
    if len(reports) != 1 or len(apks) != 1:
        raise AcceptanceError("artifact_contents_ambiguous")
    report: dict[str, str] = {}
    for line in reports[0].read_text(encoding="utf-8").splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            report[key] = value
    return apks[0], report


def parse_apk_metadata(apk: Path, expected_version: int, expected_source: str, report: dict[str, str]) -> dict:
    if not apk.is_file() or apk.stat().st_size <= 0:
        raise AcceptanceError("apk_missing")
    if report.get("source_commit") != expected_source:
        raise AcceptanceError("artifact_source_mismatch")
    if report.get("package_id") != PACKAGE_ID or int(report.get("version_code", 0)) != expected_version:
        raise AcceptanceError("artifact_report_mismatch")
    if report.get("apk_file") != apk.name:
        raise AcceptanceError("artifact_filename_mismatch")
    actual_hash = hash_file(apk)
    if actual_hash != str(report.get("sha256", "")).upper():
        raise AcceptanceError("apk_hash_mismatch")
    badging = command(["aapt", "dump", "badging", str(apk)])
    metadata = APK_PATTERN.search(badging)
    if not metadata or metadata.group(1) != PACKAGE_ID or int(metadata.group(2)) != expected_version:
        raise AcceptanceError("apk_package_or_version_mismatch")
    signer_text = command(["apksigner", "verify", "--print-certs", str(apk)])
    signer_match = re.search(r"certificate SHA-256 digest:\s*([A-Fa-f0-9:]+)", signer_text)
    if not signer_match or signer_match.group(1).replace(":", "").upper() != SIGNER_SHA256:
        raise AcceptanceError("apk_signer_mismatch")
    return {"version_code": expected_version, "sha256": actual_hash, "signer_sha256": SIGNER_SHA256}


def validate_manifest(path: Path, target_apk: Path, tag: str, expected_version: int = 41) -> dict:
    manifest = json.loads(path.read_text(encoding="utf-8"))
    if manifest.get("package_id") != PACKAGE_ID or int(manifest.get("version_code", 0)) != expected_version:
        raise AcceptanceError("manifest_package_or_version_mismatch")
    if manifest.get("signer_sha256") != SIGNER_SHA256:
        raise AcceptanceError("manifest_signer_mismatch")
    digest = str(manifest.get("sha256", "")).upper()
    if not re.fullmatch(r"[A-F0-9]{64}", digest):
        raise AcceptanceError("manifest_hash_invalid")
    if int(manifest.get("minimum_supported_version_code", 0)) >= expected_version:
        raise AcceptanceError("manifest_minimum_invalid")
    expected_url = f"https://github.com/Binsentt/Theresians-Game/releases/download/{tag}/{target_apk.name}"
    if manifest.get("download_url") != expected_url:
        raise AcceptanceError("manifest_url_mismatch")
    if int(manifest.get("size_bytes", 0)) != target_apk.stat().st_size or hash_file(target_apk) != digest:
        raise AcceptanceError("manifest_apk_size_or_hash_mismatch")
    return manifest


def verify_public_manifest_binding(path: Path, expected_sha256: str) -> None:
    expected = expected_sha256.strip().upper()
    if not re.fullmatch(r"[A-F0-9]{64}", expected):
        raise AcceptanceError("public_manifest_sha256_invalid")
    if hash_file(path) != expected:
        raise AcceptanceError("public_manifest_artifact_mismatch")


def verify_artifacts(args: argparse.Namespace) -> None:
    baseline_apk, baseline_report = load_build_report(Path(args.baseline_dir))
    target_apk, target_report = load_build_report(Path(args.target_dir))
    parse_apk_metadata(baseline_apk, args.baseline_version, args.baseline_source, baseline_report)
    parse_apk_metadata(target_apk, args.target_version, args.target_source, target_report)
    target_manifest = Path(args.target_dir) / "android-update-manifest.json"
    validate_manifest(target_manifest, target_apk, args.tag, args.target_version)
    if args.public_manifest_sha256:
        verify_public_manifest_binding(target_manifest, args.public_manifest_sha256)
    print(f"ARTIFACTS=PASS; BASELINE={args.baseline_version}; TARGET={args.target_version}; PACKAGE={PACKAGE_ID}; SIGNER={SIGNER_SHA256}")


def build_fixture() -> dict:
    return {
        "save_version": 9,
        "player_name": "QA UPDATE FIXTURE",
        "gender": "",
        "grade_level": "Grade 1",
        "student_id": SAVE_ID,
        "parent_id": "999998",
        "device_installation_id": "qa-update-emulator-only",
        "learning_cycle_version": 1,
        "learning_cycle_started_at": "2026-12-16T00:00:00Z",
        "current_quest": "Tutorial",
        "scene_path": "res://interiors/player_house.tscn",
        "current_map": "Oakleaf Village",
        "player_position": {"x": 100.0, "y": 100.0},
        "current_lives": 3,
        "max_lives": 3,
        "encounter_context": {},
        "city_of_knowledge_unlocked": False,
        "pinehill_unlocked": False,
        "journey_complete": False,
        "score": 137,
        "correct_answers": 5,
        "incorrect_answers": 1,
        "total_questions": 6,
        "progress_percentage": 12.5,
        "lesson_progress": 1,
        "total_quests_completed": 0,
        "player_level": 1,
        "experience_points": 50,
        "experience_answer_sequence": 0,
        "experience_reward_event_ids": [],
        "total_play_time": 61,
        "difficulty_level": "Easy",
        "save_date": "2026-12-16",
        "save_time": "00:00:00",
        "save_timestamp": 1797379200,
    }


class UiAcceptance:
    def __init__(self, args: argparse.Namespace):
        self.args = args
        self.evidence = Path(args.evidence_dir)
        self.evidence.mkdir(parents=True, exist_ok=True)
        self.stage = "setup"
        self.counter = 0
        self.results: dict[str, str] = {}
        self.save_sha_before = ""

    def record(self, name: str, passed: bool) -> None:
        self.results[name] = "PASS" if passed else "FAIL"
        if not passed:
            raise AcceptanceError(f"acceptance_failed:{name}")

    def capture(self, name: str, preserve: bool = True) -> tuple[Path, list[str], list[tuple[str, int, int, int, int]]]:
        if preserve:
            self.counter += 1
            image_path = self.evidence / f"{self.counter:02d}-{name}.png"
        else:
            image_path = self.evidence / ".scan.png"
        image = subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True, timeout=30)
        if image.returncode or not image.stdout.startswith(b"\x89PNG"):
            raise AcceptanceError("screenshot_failed")
        image_path.write_bytes(image.stdout)
        ocr = subprocess.run(["tesseract", str(image_path), "stdout", "--psm", "11", "tsv"], capture_output=True, text=True, timeout=30)
        if ocr.returncode:
            raise AcceptanceError("ocr_failed")
        grouped: dict[tuple[str, str, str], list[tuple[str, int, int, int, int]]] = {}
        for row in ocr.stdout.splitlines()[1:]:
            cells = row.split("\t", 11)
            if len(cells) != 12 or cells[0] != "5":
                continue
            try:
                if float(cells[10]) < 15:
                    continue
                key = (cells[2], cells[3], cells[4])
                grouped.setdefault(key, []).append((cells[11], int(cells[6]), int(cells[7]), int(cells[8]), int(cells[9])))
            except (ValueError, IndexError):
                continue
        lines: list[str] = []
        boxes: list[tuple[str, int, int, int, int]] = []
        for words in grouped.values():
            words.sort(key=lambda item: item[1])
            line = " ".join(item[0] for item in words)
            lines.append(line)
            boxes.append((line, min(item[1] for item in words), min(item[2] for item in words),
                          max(item[1] + item[3] for item in words), max(item[2] + item[4] for item in words)))
        return image_path, lines, boxes

    def wait_text(self, phrase: str, timeout: int = 60) -> tuple[Path, list[str], list[tuple[str, int, int, int, int]]]:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            frame = self.capture("scan", preserve=False)
            if matching_line(frame[1], phrase):
                return frame
            time.sleep(1.0)
        raise AcceptanceError(f"ui_text_timeout:{normalize_text(phrase)}")

    def tap_text(self, phrase: str, timeout: int = 30, exact: bool = False) -> None:
        deadline = time.monotonic() + timeout
        expected = normalize_text(phrase)
        while time.monotonic() < deadline:
            _, _, boxes = self.capture("tap-scan", preserve=False)
            for line, x1, y1, x2, y2 in boxes:
                actual = normalize_text(line)
                if ((actual == expected) if exact else (expected in actual)):
                    command(["adb", "shell", "input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2)])
                    time.sleep(1.0)
                    return
            time.sleep(1.0)
        raise AcceptanceError(f"ui_tap_timeout:{expected}")

    def adb(self, *args: str, check: bool = True, timeout: int = 45) -> str:
        return command(["adb", *args], check=check, timeout=timeout)

    def top_activity(self) -> str:
        value = self.adb("shell", "dumpsys", "activity", "activities")
        return next((line for line in value.splitlines() if "mResumedActivity" in line or "topResumedActivity" in line), "")

    def installed_version(self) -> int:
        return parse_version_code(self.adb("shell", "dumpsys", "package", PACKAGE_ID))

    def file_size(self, path: str) -> int:
        output = self.adb("shell", "stat", "-c", "%s", path, check=False)
        try:
            return int(output.splitlines()[-1])
        except (ValueError, IndexError):
            return 0

    def wait_for_partial(self, timeout: int = 90) -> int:
        deadline = time.monotonic() + timeout
        partial = f"/data/user/0/{PACKAGE_ID}/files/updates/quest-update.apk.part"
        while time.monotonic() < deadline:
            size = self.file_size(partial)
            if size >= 256 * 1024:
                return size
            time.sleep(0.5)
        raise AcceptanceError("partial_download_not_observed")

    def prepare_terms(self) -> None:
        _, lines, _ = self.capture("initial")
        if matching_line(lines, "TERMS CONDITIONS"):
            checked = False
            for _ in range(8):
                _, terms_lines, boxes = self.capture("terms")
                match = matching_line(terms_lines, "READ AND AGREE")
                if match:
                    candidate = next((box for box in boxes if normalize_text(match) in normalize_text(box[0])), None)
                    if candidate:
                        _, x1, y1, _, y2 = candidate
                        self.adb("shell", "input", "tap", str(max(12, x1 - 32)), str((y1 + y2) // 2))
                        checked = True
                        break
                self.adb("shell", "input", "swipe", "900", "820", "900", "360", "450")
                time.sleep(0.5)
            self.record("synthetic_terms_acceptance", checked)
            self.tap_text("CONTINUE", timeout=20, exact=True)
        self.wait_text("NEW GAME", timeout=90)
        self.record("game_menu_reached", True)

    def write_evidence(self) -> None:
        summary = {"stage": self.stage, "results": self.results, "baseline_version": self.args.baseline_version,
                   "target_version": self.args.target_version, "package_id": PACKAGE_ID,
                   "signer_sha256": SIGNER_SHA256, "test_type": "github_hosted_virtual_android_device"}
        (self.evidence / ".scan.png").unlink(missing_ok=True)
        (self.evidence / "sanitized-summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    def run(self) -> None:
        self.stage = "emulator_preflight"
        self.adb("wait-for-device", timeout=120)
        deadline = time.monotonic() + 120
        while time.monotonic() < deadline and self.adb("shell", "getprop", "sys.boot_completed").strip() != "1":
            time.sleep(2)
        self.adb("root", check=False)
        self.adb("wait-for-device", timeout=120)
        if self.adb("shell", "id", "-u").strip() != "0":
            raise AcceptanceError("emulator_root_required_for_synthetic_save_fixture")
        if self.adb("shell", "pm", "path", PACKAGE_ID, check=False):
            raise AcceptanceError("fresh_emulator_required_package_already_installed")
        baseline_apk, baseline_report = load_build_report(Path(self.args.baseline_dir))
        parse_apk_metadata(baseline_apk, self.args.baseline_version, self.args.baseline_source, baseline_report)

        self.stage = "baseline_install"
        if "Success" not in self.adb("install", str(baseline_apk)):
            raise AcceptanceError("baseline_install_failed")
        if self.installed_version() != self.args.baseline_version:
            raise AcceptanceError("baseline_version_mismatch")
        self.record("baseline_installed_once_without_replace", True)

        self.stage = "synthetic_save_fixture"
        fixture = self.evidence / ".synthetic-save-fixture.json"
        fixture.write_text(json.dumps(build_fixture(), separators=(",", ":")), encoding="utf-8")
        app_dir = f"/data/user/0/{PACKAGE_ID}"
        saves_dir = f"{app_dir}/files/saves"
        self.adb("shell", "mkdir", "-p", saves_dir)
        self.adb("push", str(fixture), SAVE_PATH)
        owner = self.adb("shell", "stat", "-c", "%u:%g", app_dir).strip()
        self.adb("shell", "chown", owner, SAVE_PATH)
        self.adb("shell", "chmod", "600", SAVE_PATH)
        self.save_sha_before = self.adb("shell", "sha256sum", SAVE_PATH).split()[0].upper()
        fixture.unlink(missing_ok=True)
        self.record("synthetic_game_save_seeded", True)

        self.stage = "launch_and_terms"
        self.adb("shell", "monkey", "-p", PACKAGE_ID, "1")
        self.prepare_terms()
        self.stage = "updater_discovery"
        self.wait_text("UPDATE AVAILABLE", timeout=90)
        self.record("in_game_update_discovery", True)
        self.capture("update-dialog")

        self.stage = "safe_cancel"
        self.tap_text("LATER", timeout=30, exact=True)
        time.sleep(5)
        _, lines, _ = self.capture("later-closed")
        self.record("later_cancels_before_download", not matching_line(lines, "UPDATE AVAILABLE"))
        self.record("no_download_on_cancel", self.file_size(f"/data/user/0/{PACKAGE_ID}/files/updates/quest-update.apk.part") == 0)

        self.stage = "download_cancel"
        self.adb("shell", "am", "force-stop", PACKAGE_ID)
        self.adb("shell", "monkey", "-p", PACKAGE_ID, "1")
        self.wait_text("UPDATE AVAILABLE", timeout=90)
        command(["adb", "emu", "network", "speed", "edge"], check=False)
        self.tap_text("DOWNLOAD UPDATE", timeout=30, exact=True)
        partial_size = self.wait_for_partial()
        self.record("download_partial_observed", partial_size > 0)
        progress_frame = self.capture("download-progress")
        self.record("download_progress_status_visible", matching_line(progress_frame[1], "DOWNLOADING") is not None)
        self.tap_text("LATER", timeout=20, exact=True)
        time.sleep(2)
        self.record("mid_download_cancel_removes_partial", self.file_size(f"/data/user/0/{PACKAGE_ID}/files/updates/quest-update.apk.part") == 0)
        self.record("cancel_keeps_baseline_installed", self.installed_version() == self.args.baseline_version)

        self.stage = "interrupted_download"
        self.adb("shell", "am", "force-stop", PACKAGE_ID)
        self.adb("shell", "monkey", "-p", PACKAGE_ID, "1")
        self.wait_text("UPDATE AVAILABLE", timeout=90)
        self.tap_text("DOWNLOAD UPDATE", timeout=30, exact=True)
        partial_size = self.wait_for_partial()
        self.record("retry_test_partial_observed", partial_size > 0)
        self.adb("shell", "svc", "wifi", "disable", check=False)
        self.adb("shell", "svc", "data", "disable", check=False)
        self.adb("shell", "cmd", "connectivity", "airplane-mode", "enable", check=False)
        self.wait_text("RETRY DOWNLOAD", timeout=150)
        self.capture("retry-required")
        stable_sizes = []
        for _ in range(5):
            stable_sizes.append(self.file_size(f"/data/user/0/{PACKAGE_ID}/files/updates/quest-update.apk.part"))
            time.sleep(1)
        self.record("failed_download_waits_for_user", len(set(stable_sizes)) == 1)
        self.adb("shell", "cmd", "connectivity", "airplane-mode", "disable", check=False)
        self.adb("shell", "svc", "wifi", "enable", check=False)
        self.adb("shell", "svc", "data", "enable", check=False)
        command(["adb", "emu", "network", "speed", "full"], check=False)
        time.sleep(8)

        self.stage = "user_retry_and_integrity"
        self.tap_text("RETRY DOWNLOAD", timeout=30, exact=True)
        self.wait_text("DOWNLOAD VERIFIED", timeout=240)
        self.record("user_initiated_retry_and_download_integrity", True)
        self.capture("download-verified")
        self.wait_text("INSTALL UPDATE", timeout=20)

        self.stage = "installer_permission"
        _, lines, _ = self.capture("pre-install")
        if matching_line(lines, "ALLOW INSTALL"):
            self.tap_text("ALLOW INSTALL", timeout=15, exact=True)
            self.wait_text("ALLOW FROM THIS SOURCE", timeout=30)
            self.tap_text("ALLOW FROM THIS SOURCE", timeout=15)
            self.adb("shell", "input", "keyevent", "4")
            self.wait_text("INSTALL UPDATE", timeout=30)

        self.stage = "system_installer_confirmation"
        self.tap_text("INSTALL UPDATE", timeout=30, exact=True)
        deadline = time.monotonic() + 45
        installer_frame = None
        while time.monotonic() < deadline:
            top = normalize_text(self.top_activity())
            if "PACKAGEINSTALLER" in top or "INSTALLATIONCONTROLLER" in top:
                installer_frame = self.capture("system-installer")
                break
            time.sleep(1)
        if installer_frame is None:
            raise AcceptanceError("android_system_installer_not_opened")
        self.record("android_installer_confirmation_shown", True)
        if not matching_line(installer_frame[1], "INSTALL"):
            raise AcceptanceError("installer_confirmation_button_not_visible")
        self.tap_text("INSTALL", timeout=20, exact=True)

        self.stage = "post_install_verification"
        deadline = time.monotonic() + 180
        while time.monotonic() < deadline:
            if self.installed_version() == self.args.target_version:
                break
            time.sleep(2)
        self.record("target_version_installed_in_place", self.installed_version() == self.args.target_version)
        self.capture("updated-game")
        save_sha_after = self.adb("shell", "sha256sum", SAVE_PATH).split()[0].upper()
        self.record("synthetic_save_hash_preserved", save_sha_after == self.save_sha_before)
        if save_sha_after != self.save_sha_before:
            raise AcceptanceError("synthetic_save_changed")

        installed_path = self.adb("shell", "pm", "path", PACKAGE_ID).split(":", 1)[-1].strip()
        pulled_apk = self.evidence / "installed-updated-base.apk"
        self.adb("pull", installed_path, str(pulled_apk))
        installed_signer = command(["apksigner", "verify", "--print-certs", str(pulled_apk)])
        match = re.search(r"certificate SHA-256 digest:\s*([A-Fa-f0-9:]+)", installed_signer)
        if not match or match.group(1).replace(":", "").upper() != SIGNER_SHA256:
            raise AcceptanceError("installed_signer_mismatch")
        pulled_apk.unlink(missing_ok=True)
        self.record("installed_signing_identity_verified", True)

        self.stage = "relaunch"
        self.adb("shell", "monkey", "-p", PACKAGE_ID, "1")
        self.wait_text("NEW GAME", timeout=90)
        self.record("updated_game_relaunched", True)
        self.results["synthetic_save_sha256"] = save_sha_after
        self.stage = "complete"
        self.write_evidence()
        print(f"ANDROID_UPDATER_UI_ACCEPTANCE=PASS; BASELINE={self.args.baseline_version}; TARGET={self.args.target_version}; PACKAGE={PACKAGE_ID}; SYNTHETIC_SAVE=PRESERVED; SIGNER={SIGNER_SHA256}")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser()
    subs = parser.add_subparsers(dest="command", required=True)
    verify = subs.add_parser("verify-artifacts")
    verify.add_argument("--baseline-dir", required=True)
    verify.add_argument("--target-dir", required=True)
    verify.add_argument("--baseline-version", required=True, type=int)
    verify.add_argument("--baseline-source", required=True)
    verify.add_argument("--target-version", required=True, type=int)
    verify.add_argument("--target-source", required=True)
    verify.add_argument("--tag", required=True)
    verify.add_argument("--public-manifest-sha256", default="")
    accept = subs.add_parser("accept")
    accept.add_argument("--baseline-dir", required=True)
    accept.add_argument("--target-dir", required=True)
    accept.add_argument("--baseline-version", required=True, type=int)
    accept.add_argument("--baseline-source", required=True)
    accept.add_argument("--target-version", required=True, type=int)
    accept.add_argument("--tag", required=True)
    accept.add_argument("--evidence-dir", required=True)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    if args.command == "verify-artifacts":
        verify_artifacts(args)
        return 0
    runner = UiAcceptance(args)
    try:
        runner.run()
        return 0
    except Exception as exc:
        runner.stage = str(getattr(runner, "stage", "unknown"))
        runner.results["failure"] = type(exc).__name__ + ":" + str(exc)
        runner.write_evidence()
        print(f"ANDROID_UPDATER_UI_ACCEPTANCE=FAIL; STAGE={runner.stage}; CAUSE={str(exc)}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
