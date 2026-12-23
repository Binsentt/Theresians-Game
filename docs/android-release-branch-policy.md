# Android release branch policy

## Scope

`android-release` is the only branch that can produce signed Android release candidates. Changes merge through reviewed pull requests; the push workflow builds the exact merged commit and creates a **draft** release only. No workflow publishes a public release. A repository owner must review and publish each draft manually. Publishing updates the public `/releases/latest/download/android-update-manifest.json` endpoint and changes the update offered to every compatible installed client.

The branch starts from approved updater candidate `f9058d2ce177c2b333b9fc719ecb20bf7082df21`. PR #32 remains separate, open and unmerged.

## Required branch ruleset

An owner with repository administration access must activate a ruleset for `android-release` before merging the release-automation PR:

- Require pull requests and one approving review.
- Dismiss stale approvals and require approval of the latest push.
- Require conversation resolution.
- Require both exact checks:
  - `Android Updater Validation / Godot updater tests and native plugin build`
  - `Android Release Runtime Validation / Godot 4.6.1 headless runtime suite`
- Require the branch to be up to date.
- Block force pushes and branch deletion.
- Configure no bypass actors for routine release changes.

Select the check contexts exactly as GitHub displays them after the first successful PR to `android-release`; do not guess a context name. The shared Godot Runtime Regression workflow keeps its existing main/iOS branch policy; an Android-only caller runs it for android-release PRs. The GitHub connection available for this task can read repository rulesets but cannot write them. The repository currently has no active `android-release` rule. The admin action is in **Settings → Rules → Rulesets**.

The Android signing secrets and `ANDROID_INTERNAL_VERSION_BASE` remain unchanged. Do not expose signing material to PRs.

## Build and draft release safeguards

Workflow: `.github/workflows/android-internal-apk.yml`.

A push to `android-release` builds the exact triggering SHA using the existing signed Internal APK workflow and emits the existing package ID, arm64 ABI, signer, source SHA, version, APK SHA-256, byte count, and manifest. The version code is derived from the existing base plus the workflow run number, then checked against all existing `android-v0.0.N-internal` tags. The workflow fails closed if remote tag lookup fails, the value is not strictly higher, or it exceeds Android's supported range.

The draft job verifies the APK, report, manifest and release URL against one another, then creates a non-public draft from that exact source commit. It refuses to overwrite a tag or release. The workflow token gets `contents: write` only in that draft job. No public publication or silent update is automated.

## Review and acceptance sequence

1. Review and merge the default-branch infrastructure PR. This installs the UI acceptance workflow and makes its manual dispatch available from `main`.
2. Activate the `android-release` ruleset described above.
3. Review and merge the release-automation PR into `android-release`. The resulting push builds a signed APK and creates a draft release.
4. An owner inspects the draft's source, APK and manifest, then separately authorizes publication. Until then, v41 and its update URL remain unpublished.
5. After the exact v41 release is public and still latest, dispatch `Android Updater Cloud UI Acceptance` from `main`. It runs independent v39→v41 and v40→v41 virtual-device paths and stops before emulator startup if the public release/manifest does not match.

The existing v39/v40 bootstrap artifacts are enough to validate both baselines against one v41 release. This avoids intermediate public releases. Android still asks the user to confirm installation. Versions below manifest minimum versionCode 36 require a one-time manual bootstrap install; compatible clients at version 36 or above can use the in-game updater.
