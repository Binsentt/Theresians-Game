# Android updater cloud UI acceptance

## Current status

The v39, v40, and v41 signed APK artifacts and their build reports were already inspected. The successful cloud run `49734348250` covered a Package Manager in-place update sequence with a synthetic app-private marker. It did **not** exercise the game's updater UI.

No public Android release exists yet. The public `/releases/latest/download/android-update-manifest.json` endpoint is currently unavailable. The manual UI workflow checks that the exact v41 tag and source are public and latest before it downloads artifacts or starts an emulator; it fails closed before emulator provisioning otherwise.

## Planned UI test

After an owner separately publishes the exact v41 release, the manual workflow verifies:
- the release tag is public and latest and points at `f9058d2ce177c2b333b9fc719ecb20bf7082df21`;
- the public updater manifest bytes match the manifest in the previously verified v41 Actions artifact;
- the v39 and v40 bootstrap APK metadata, source, package, version and signer;
- the v41 artifact's package, version, signer, manifest, download URL and APK SHA-256.

It then uses a fresh GitHub-hosted virtual Android emulator for each baseline. The only initial install is a plain baseline install into the empty emulator. The **update under test** uses the game UI: discovery, Later, download, partial-file cancellation, interrupted download, user-tapped retry, verified APK, Android's installer confirmation and in-place update. It checks installed version, signing identity, a synthetic app-private save-file hash and app relaunch to the game's main menu.

The fixture uses synthetic ID `999999`, is written only to the disposable emulator's app-private storage, and never logs in or calls the game API. It proves file preservation and launch to the main menu. It is not an actual account save/load, gameplay-session test, physical-device test or end-user acceptance. Those require a separately authorized tester profile/device path.

GitHub-hosted standard runners are no-cost for a public repository. The workflow is manual-only and never publishes releases. Screenshots and a sanitized stage/result summary are retained as a 14-day Actions artifact.

## Version sequence

A single v41 publication can test both existing baselines independently (v39 to v41 and v40 to v41) on two fresh virtual devices. This is safer than publishing unnecessary intermediate versions. Since the app checks the public latest release, publishing v41 changes the update offered to every compatible updater-enabled client. Users must confirm installation in Android; this is not silent installation.

## Optional Firebase physical-device path

Firebase's current Test Lab quota/pricing page lists no-cost Spark quotas including five physical-device test runs per project/day and ten virtual-device runs/day. The current Firebase Console instrumentation setup page also states that the project must be on Blaze (billing linked). Because those official pages disagree, do not create a project, change plans, link billing, or run a Firebase test under this task. If an existing Firebase project is available, an owner can first check its plan and the console's Test Lab entry without enabling billing; stop if it requires Blaze.

Firebase instrumentation testing requires the app APK plus a separate Espresso/UI Automator test APK. The GitHub ADB/OCR harness is not an instrumentation APK, and no Firebase project or instrumented test APK is configured for this repo. A Firebase physical test is therefore not ready. Do not substitute Robo exploration for installer-confirmation assertions.

Official references:
- [Test Lab quotas and pricing](https://firebase.google.com/docs/test-lab/usage-quotas-pricing)
- [Test Lab instrumentation testing](https://firebase.google.com/docs/test-lab/android/instrumentation-test)
- [Test Lab Console setup](https://firebase.google.com/docs/test-lab/android/firebase-console)
- [GitHub-hosted runner availability](https://docs.github.com/en/actions/how-tos/write-workflows/choose-where-workflows-run/choose-the-runner-for-a-job)
