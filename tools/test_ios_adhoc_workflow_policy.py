#!/usr/bin/env python3
"""Static safety contracts for the credential-gated Ad Hoc release workflow."""
from __future__ import annotations
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOWS = ROOT / ".github" / "workflows"

def workflow(name):
    return (WORKFLOWS / name).read_text(encoding="utf-8")

def job(text, name):
    match = re.search(rf"(?ms)^  {re.escape(name)}:\n(.*?)(?=^  [A-Za-z0-9_-]+:\s*$|\Z)", text)
    if not match:
        raise AssertionError(f"Missing workflow job: {name}")
    return match.group(1)

def permissions(text):
    values = []
    lines = text.splitlines()
    for index, line in enumerate(lines):
        match = re.match(r"^( *)permissions:\s*$", line)
        if not match:
            continue
        indent = len(match.group(1))
        for child in lines[index + 1:]:
            if not child.strip():
                continue
            child_indent = len(child) - len(child.lstrip())
            if child_indent <= indent:
                break
            if child_indent == indent + 2:
                value = re.fullmatch(r"[A-Za-z0-9_-]+:\s*(read|none|write)\s*", child.strip())
                if not value:
                    raise AssertionError(f"Unknown permission: {child}")
                values.append(value.group(1))
    return values

class AdHocWorkflowPolicyTests(unittest.TestCase):
    def setUp(self):
        self.adhoc = workflow("ios-adhoc-release.yml")
        self.runtime = workflow("godot-runtime-regression.yml")
        self.unsigned = workflow("ios-unsigned-release.yml")
        self.pr_ci = workflow("ios-adhoc-pr-validation.yml")
        self.diagnostic = workflow("ios-signing-asset-diagnostic.yml")
        self.signed = job(self.adhoc, "signed-adhoc")
        self.release_guide = (ROOT / "docs" / "IOS_ADHOC_RELEASE.md").read_text(encoding="utf-8")

    def test_all_related_token_permissions_are_read_only(self):
        for name, text in (("adhoc", self.adhoc), ("diagnostic", self.diagnostic),
                           ("runtime", self.runtime), ("unsigned", self.unsigned),
                           ("pr-ci", self.pr_ci)):
            with self.subTest(workflow=name):
                scopes = permissions(text)
                self.assertTrue(scopes)
                self.assertTrue(set(scopes) <= {"read", "none"}, scopes)

    def test_required_pr_checks_cover_main_and_ios_release_without_path_filters(self):
        for name, text, expected_events in (
            ("Godot runtime", self.runtime, ["pull_request", "workflow_call", "workflow_dispatch"]),
            ("Ad Hoc policy", self.pr_ci, ["pull_request"]),
        ):
            with self.subTest(workflow=name):
                match = re.search(r"(?ms)^on:\n(.*?)(?=^[A-Za-z][A-Za-z0-9_-]*:\s*$|\Z)", text)
                self.assertIsNotNone(match)
                events = re.findall(r"(?m)^  ([A-Za-z_][A-Za-z0-9_-]*):", match.group(1))
                self.assertEqual(events, expected_events)
                pull_request = re.search(
                    r"(?ms)^  pull_request:\n(.*?)(?=^  [A-Za-z_][A-Za-z0-9_-]*:|\Z)",
                    match.group(1),
                )
                self.assertIsNotNone(pull_request)
                trigger = pull_request.group(1)
                branches = re.findall(r"(?m)^      - ([A-Za-z0-9_-]+)\s*$", trigger)
                self.assertEqual(branches, ["main", "ios-release"])
                self.assertNotRegex(trigger, r"(?m)^    paths(?:-ignore)?:")

    def test_runtime_pull_request_validation_stays_on_the_exact_merge_commit(self):
        self.assertIn('expected_pr_ref="refs/pull/${PULL_REQUEST_NUMBER}/merge"', self.runtime)
        self.assertIn('if [[ "$GODOT_TEST_REF" != "$GITHUB_SHA" ]]', self.runtime)
        self.assertIn('expected_sha="$GITHUB_SHA"', self.runtime)
        self.assertIn('if [[ "$test_sha" != "$expected_sha" ]]', self.runtime)
        self.assertIn("GODOT_VERSION: 4.6.1", self.runtime)

    def test_ios_release_ruleset_required_contexts_are_documented(self):
        self.assertIn(
            "Godot Runtime Regression / Godot 4.6.1 headless runtime suite",
            self.release_guide,
        )
        self.assertIn(
            "iOS Ad Hoc PR Validation / Lint gated Ad Hoc workflow and synthetic profile contract",
            self.release_guide,
        )

    def test_pr_validation_has_no_secrets_or_distribution_operations(self):
        for token in ("secrets.", "vars.", "contents: write", "actions: write",
                      "xcodebuild", "codesign", "upload-artifact", "workflow_dispatch"):
            with self.subTest(token=token):
                self.assertNotIn(token, self.pr_ci)

    def test_pr_validation_pins_actionlint_and_runs_synthetic_tests(self):
        self.assertIn('version="1.7.12"', self.pr_ci)
        self.assertIn("actionlint_${version}_linux_amd64.tar.gz", self.pr_ci)
        self.assertIn("8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8", self.pr_ci)
        self.assertIn("tools.test_ios_adhoc_profile_validation", self.pr_ci)
        self.assertIn("tools.test_ios_adhoc_workflow_policy", self.pr_ci)
        self.assertIn("tools.test_ios_adhoc_release_history", self.pr_ci)
        self.assertIn("tools/test_ios_pkcs12_keychain_compat_macos.sh", self.pr_ci)
        self.assertIn("macos-pkcs12-compatibility:", self.pr_ci)

    def test_adhoc_signing_uses_reviewed_compatibility_on_intel_runner(self):
        self.assertIn("runs-on: macos-15-intel", self.adhoc)
        self.assertIn("runs-on: macos-15-intel", self.diagnostic)
        for text in (self.adhoc, self.diagnostic):
            with self.subTest(workflow="Ad Hoc signing path"):
                self.assertIn("source tools/ios_pkcs12_keychain_compat.sh", text)
                self.assertIn("ios_reencode_pkcs12_for_keychain", text)
                self.assertIn('security import "$compat_p12"', text)
        self.assertNotIn("p12_flags[@]", self.diagnostic)
        self.assertIn("runs-on: macos-15-intel", self.pr_ci)
        self.assertNotIn("secrets.", self.pr_ci)

    def test_release_workflow_is_limited_to_release_branch_or_manual_run(self):
        self.assertRegex(self.adhoc, r"(?ms)^on:\n  push:\n    branches:\n      - ios-release\n")
        self.assertNotRegex(self.adhoc, r"(?m)^  pull_request:")
        self.assertRegex(self.adhoc, r"(?ms)build_signed:\n.*?default: false")

    def test_signing_requires_all_three_gates(self):
        condition = re.search(r"(?m)^    if: (.+)$", self.signed)
        self.assertIsNotNone(condition)
        for required in ("vars.IOS_ADHOC_SIGNING_ENABLED == 'true'",
                         "inputs.build_signed == true",
                         "needs.signing-gate.result == 'success'",
                         "github.ref == 'refs/heads/ios-release'"):
            self.assertIn(required, condition.group(1))
        self.assertIn("name: ios-adhoc-release", self.signed)

    def test_environment_reviewer_and_branch_are_checked(self):
        self.assertIn('rule.get("type") == "required_reviewers"', self.adhoc)
        self.assertIn('rule.get("prevent_self_review") is True', self.adhoc)
        self.assertIn('names != ["ios-release"]', self.adhoc)

    def test_apple_secrets_only_appear_in_gated_signing_job(self):
        start = self.adhoc.index("  signed-adhoc:")
        self.assertNotIn("${{ secrets.", self.adhoc[:start])
        for match in re.finditer(r"\$\{\{\s*secrets\.([A-Z0-9_]+)", self.adhoc):
            self.assertGreaterEqual(match.start(), start)

    def test_udid_secret_is_step_scoped_not_job_wide(self):
        pre_steps = self.signed.split("    steps:", 1)[0]
        self.assertNotIn("IOS_ADHOC_EXPECTED_DEVICE_UDIDS", pre_steps)
        self.assertIn("IOS_ADHOC_EXPECTED_DEVICE_UDIDS: ${{ secrets.IOS_ADHOC_EXPECTED_DEVICE_UDIDS }}", self.signed)

    def test_private_destination_is_checked_before_import_and_publish(self):
        self.assertLess(self.adhoc.index("Verify the private release repository before importing Apple credentials"),
                        self.adhoc.index("Validate and import Apple Distribution assets"))
        self.assertLess(self.adhoc.index("Validate and import Apple Distribution assets"),
                        self.adhoc.index("Publish verified IPA to the private release repository"))
        self.assertIn('repo.get("private") is not True', self.adhoc)
        self.assertIn('IOS_ADHOC_RELEASE_REPOSITORY" == "$GITHUB_REPOSITORY"', self.adhoc)

    def test_release_history_check_uses_scoped_token_before_apple_credentials(self):
        preflight_start = self.adhoc.index(
            "Verify the private release repository before importing Apple credentials"
        )
        preflight_end = self.adhoc.index(
            "Verify the private HTTPS installation host before importing Apple credentials"
        )
        preflight = self.adhoc[preflight_start:preflight_end]
        self.assertIn(
            "IOS_ADHOC_RELEASE_TOKEN: ${{ secrets.IOS_ADHOC_RELEASE_TOKEN }}",
            preflight,
        )
        self.assertIn("python3 -m tools.ios_adhoc_release_history", preflight)
        self.assertLess(
            preflight.index("python3 -m tools.ios_adhoc_release_history"),
            self.adhoc.index("Validate and import Apple Distribution assets"),
        )

    def test_ota_host_upload_is_opt_in_and_only_after_signed_ipa_verification(self):
        install_page_guard = "if: ${{ github.event_name == 'workflow_dispatch' && inputs.publish_install_page == true && vars.IOS_ADHOC_OTA_ENABLED == 'true' }}"
        self.assertEqual(self.adhoc.count(install_page_guard), 3)
        self.assertRegex(self.adhoc, r"(?ms)publish_install_page:\n.*?default: false")
        self.assertNotRegex(self.adhoc, r"(?m)^\s*IOS_ADHOC_OTA_ENABLED:\s*['\"]?true['\"]?\s*$")
        ota_preflight = self.adhoc.index("Verify the private HTTPS installation host before importing Apple credentials")
        signing_import = self.adhoc.index("Validate and import Apple Distribution assets")
        self.assertLess(ota_preflight, signing_import)
        self.assertIn("/admin/health", self.adhoc)
        stage = self.adhoc.index("Stage verified IPA on the private HTTPS installation host")
        verify = self.adhoc.index("Verify signed IPA, profile eligibility, and game resources")
        private_publish = self.adhoc.index("Publish verified IPA to the private release repository")
        ota_promote = self.adhoc.index("Promote the approved release on the private HTTPS installation host")
        cleanup = self.adhoc.index("Remove temporary Ad Hoc signing materials")
        self.assertLess(verify, stage)
        self.assertLess(stage, private_publish)
        self.assertLess(private_publish, ota_promote)
        private_publish_step = self.adhoc[private_publish:ota_promote]
        self.assertNotIn("if: ${{ vars.IOS_ADHOC_OTA_ENABLED", private_publish_step)
        self.assertLess(ota_promote, cleanup)
        self.assertIn("IOS_ADHOC_OTA_UPLOAD_TOKEN: ${{ secrets.IOS_ADHOC_OTA_UPLOAD_TOKEN }}", self.adhoc)
        self.assertIn("GitHub release URLs are not valid OTA installer hosts", self.adhoc)

    def test_ota_validation_uses_an_explicit_node_runtime(self):
        self.assertIn("actions/setup-node@a0853c24544627f65ddf259abe73b1d18a591444", self.pr_ci)
        self.assertIn("node-version: 22", self.pr_ci)
        self.assertIn("package-manager-cache: false", self.pr_ci)

    def test_reusable_workflow_calls_have_required_markers(self):
        self.assertIn("reusable_call: true", job(self.adhoc, "runtime-regression"))
        self.assertIn("release_pipeline: true", job(self.adhoc, "unsigned-release"))

if __name__ == "__main__":
    unittest.main(verbosity=2)
