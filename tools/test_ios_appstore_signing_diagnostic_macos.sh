#!/bin/bash
set -euo pipefail

workflow_path="${1:-.github/workflows/ios-appstore-signing-diagnostic.yml}"
helper_path="${2:-tools/ios_pkcs12_keychain_compat.sh}"
if [[ ! -f "$helper_path" ]]; then
  echo "RESULT=PKCS12_HELPER_MISSING"
  exit 1
fi
if [[ ! -f "$workflow_path" ]]; then
  echo "RESULT=WORKFLOW_FILE_MISSING"
  exit 1
fi

tmp="$(mktemp -d)"
active_keychain=""
cleanup_failed=false
cleanup_keychain() {
  if [[ -n "$active_keychain" && -e "$active_keychain" ]]; then
    if ! security delete-keychain "$active_keychain" >/dev/null 2>&1; then
      cleanup_failed=true
    fi
  fi
  if [[ -n "$active_keychain" && -e "$active_keychain" ]]; then
    cleanup_failed=true
  fi
  active_keychain=""
}
cleanup_test() {
  local original_status=$?
  trap - EXIT
  cleanup_keychain
  if ! rm -rf "$tmp" 2>/dev/null || [[ -e "$tmp" ]]; then
    cleanup_failed=true
  fi
  if [[ "$cleanup_failed" == "true" ]]; then
    echo "SYNTHETIC_TEMP_CLEANUP=FAIL"
    exit 1
  fi
  echo "SYNTHETIC_TEMP_CLEANUP=PASS"
  exit "$original_status"
}
trap cleanup_test EXIT

python3 - "$workflow_path" "$tmp/helpers.sh" <<'PY'
import pathlib
import sys

source = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
target = pathlib.Path(sys.argv[2])
begin = "# BEGIN tested diagnostic helpers"
end = "# END tested diagnostic helpers"
inside = False
found_begin = found_end = False
lines = []
for line in source:
    marker = line.strip()
    if marker == begin:
        if inside or found_begin:
            raise SystemExit("RESULT=HELPER_MARKER_INVALID")
        inside = True
        found_begin = True
        continue
    if marker == end:
        if not inside:
            raise SystemExit("RESULT=HELPER_MARKER_INVALID")
        inside = False
        found_end = True
        continue
    if inside:
        if not line.strip():
            lines.append("")
            continue
        if not line.startswith("          "):
            raise SystemExit("RESULT=HELPER_INDENT_INVALID")
        lines.append(line[10:])
if inside or not found_begin or not found_end or not lines:
    raise SystemExit("RESULT=HELPER_BLOCK_MISSING")
target.write_text("\n".join(lines) + "\n", encoding="utf-8")
PY

# Use OpenSSL 3 so the legacy-fixture path is available on macOS runners.
OPENSSL_BIN="${OPENSSL_BIN:-openssl}"
export OPENSSL_BIN
if ! "$OPENSSL_BIN" version >/dev/null 2>&1; then
  echo "RESULT=OPENSSL_UNAVAILABLE"
  exit 1
fi
"$OPENSSL_BIN" pkcs12 -help >"$tmp/pkcs12-help.txt" 2>&1 || true
if ! grep -q -- "-legacy" "$tmp/pkcs12-help.txt"; then
  echo "RESULT=OPENSSL_LEGACY_MODE_UNAVAILABLE"
  exit 1
fi

# All identities and passwords below are synthetic and local to this runner.
fixture_password="synthetic-test-only"
keychain_password="synthetic-keychain-only"
"$OPENSSL_BIN" req -x509 -newkey rsa:2048 -nodes -sha256 \
  -subj "/CN=synthetic-code-signing-identity" -days 2 \
  -keyout "$tmp/fixture-key.pem" -out "$tmp/fixture-cert.pem" \
  -addext "basicConstraints=critical,CA:FALSE" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=codeSigning" \
  >/dev/null 2>&1
"$OPENSSL_BIN" pkcs12 -export \
  -inkey "$tmp/fixture-key.pem" -in "$tmp/fixture-cert.pem" \
  -out "$tmp/standard.p12" -passout "pass:$fixture_password" \
  >/dev/null 2>&1
"$OPENSSL_BIN" pkcs12 -legacy -export \
  -inkey "$tmp/fixture-key.pem" -in "$tmp/fixture-cert.pem" \
  -out "$tmp/legacy.p12" -passout "pass:$fixture_password" \
  >/dev/null 2>&1

if grep -q 'p12_flags' "$workflow_path"; then
  echo "RESULT=EMPTY_ARRAY_EXPANSION_REMAINS"
  exit 1
fi
if [[ "$(grep -c 'RESULT=DIAGNOSTIC_PASS' "$workflow_path")" -ne 1 ]] ||
   ! grep -q 'diagnostic_complete=true' "$workflow_path" ||
   ! grep -Fq 'diagnostic_terminal_result "$original_status" "$diagnostic_complete" "$cleanup_failed"' "$workflow_path"; then
  echo "RESULT=TERMINAL_RESULT_GUARD_MISSING"
  exit 1
fi
if [[ "$(grep -c 'run_pkcs12 "$parse_mode" -in "$p12"' "$workflow_path")" -ne 2 ]]; then
  echo "RESULT=PKCS12_MODE_HELPER_NOT_USED"
  exit 1
fi

source "$tmp/helpers.sh"
source "$helper_path"
test_count=3

for mode in standard legacy; do
  p12="$tmp/$mode.p12"
  run_pkcs12 "$mode" -in "$p12" -passin "pass:$fixture_password" -info -noout \
    >"$tmp/$mode-info.txt" 2>&1
  run_pkcs12 "$mode" -in "$p12" -passin "pass:$fixture_password" \
    -clcerts -nokeys -out "$tmp/$mode-cert.pem" 2>/dev/null
  run_pkcs12 "$mode" -in "$p12" -passin "pass:$fixture_password" \
    -nocerts -nodes -out "$tmp/$mode-key.pem" 2>/dev/null
  [[ -s "$tmp/$mode-cert.pem" && -s "$tmp/$mode-key.pem" ]]
  test_count=$((test_count + 1))
  if [[ "$mode" == "standard" ]]; then
    echo "SYNTHETIC_PKCS12_STANDARD=PASS"
  else
    echo "SYNTHETIC_PKCS12_LEGACY=PASS"
  fi

  compat_path="$tmp/$mode-keychain-compatible.p12"
  compat_work="$tmp/$mode-compat-work"
  IOS_P12_SOURCE_PASSWORD="$fixture_password"
  export IOS_P12_SOURCE_PASSWORD
  if ! ios_reencode_pkcs12_for_keychain "$p12" "$compat_path" "$compat_work" "synthetic-$mode" >"$tmp/$mode-reencode.log" 2>&1; then
    echo "RESULT=SYNTHETIC_REENCODE_FAILED"
    exit 1
  fi
  unset IOS_P12_SOURCE_PASSWORD
  [[ -s "$compat_path" && -d "$compat_work" ]]
  grep -q '^PKCS12_REENCODE=PASS$' "$tmp/$mode-reencode.log"
  grep -q '^PKCS12_REENCODE_CIPHER=PBE-SHA1-3DES$' "$tmp/$mode-reencode.log"
  grep -q '^PKCS12_REENCODE_MAC=SHA1$' "$tmp/$mode-reencode.log"
  grep -q '^PKCS12_REENCODE_ITERATIONS=200000$' "$tmp/$mode-reencode.log"
  if grep -Fq "$fixture_password" "$tmp/$mode-reencode.log" ||
     grep -Eq 'BEGIN (RSA |EC |ENCRYPTED )?PRIVATE KEY|BEGIN CERTIFICATE' "$tmp/$mode-reencode.log"; then
    echo "RESULT=SYNTHETIC_REENCODE_OUTPUT_LEAK"
    exit 1
  fi
  [[ "$(stat -f '%Lp' "$compat_work")" == "700" ]]
  [[ "$(stat -f '%Lp' "$compat_work/source-key.pem")" == "600" ]]
  [[ "$(stat -f '%Lp' "$compat_path")" == "600" ]]
  test_count=$((test_count + 1))

  active_keychain="$tmp/$mode.keychain-db"
  if ! security create-keychain -p "$keychain_password" "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_CREATE_FAILED"
    exit 1
  fi
  if ! security set-keychain-settings -lut 300 "$active_keychain" >/dev/null 2>&1 ||
     ! security unlock-keychain -p "$keychain_password" "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_SETUP_FAILED"
    exit 1
  fi
  if ! security import "$compat_path" -k "$active_keychain" -P "$IOS_P12_TEMP_PASSWORD" \
       -T /usr/bin/codesign -T /usr/bin/security >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_IMPORT_FAILED"
    exit 1
  fi
  unset IOS_P12_TEMP_PASSWORD
  if ! security set-key-partition-list -S apple-tool:,apple: -k "$keychain_password" \
       "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEY_PERMISSION_FAILED"
    exit 1
  fi
  expected_identity="$("$OPENSSL_BIN" x509 -in "$tmp/fixture-cert.pem" -noout -fingerprint -sha1 |
    sed 's/.*=//' | tr -d ':' | tr '[:lower:]' '[:upper:]')"
  certificate_output="$(security find-certificate -a -Z "$active_keychain" 2>/dev/null || true)"
  identity_output="$(security find-identity -p codesigning "$active_keychain" 2>/dev/null || true)"
  if [[ ! "$expected_identity" =~ ^[A-F0-9]{40}$ ]] ||
     ! grep -Fqi "$expected_identity" <<<"$certificate_output" ||
     ! grep -Fqi "$expected_identity" <<<"$identity_output"; then
    echo "RESULT=SYNTHETIC_IDENTITY_MISMATCH"
    exit 1
  fi
  test_count=$((test_count + 1))

  printf 'int main(void) { return 0; }\n' > "$tmp/$mode-smoke.c"
  if ! /usr/bin/clang -Werror -o "$tmp/$mode-smoke" "$tmp/$mode-smoke.c" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_CODESIGN_FIXTURE_BUILD_FAILED"
    exit 1
  fi
  if ! /usr/bin/codesign --force --sign "$expected_identity" --keychain "$active_keychain" \
       --timestamp=none "$tmp/$mode-smoke" >/dev/null 2>&1 ||
     ! /usr/bin/codesign --verify --strict --verbose=0 "$tmp/$mode-smoke" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_CODESIGN_SMOKE_FAILED"
    exit 1
  fi
  mode_upper="$(printf '%s' "$mode" | tr '[:lower:]' '[:upper:]')"
  echo "SYNTHETIC_PKCS12_${mode_upper}_KEYCHAIN_IMPORT=PASS"
  echo "SYNTHETIC_PKCS12_${mode_upper}_CODESIGN=PASS"
  test_count=$((test_count + 1))
  cleanup_keychain
  if [[ "$cleanup_failed" == "true" ]]; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_CLEANUP_FAILED"
    exit 1
  fi
done

if diagnostic_terminal_result 0 false false >"$tmp/incomplete.txt"; then
  echo "RESULT=INCOMPLETE_RUN_ACCEPTED"
  exit 1
fi
grep -q '^CLEANUP=PASS$' "$tmp/incomplete.txt"
grep -q '^RESULT=DIAGNOSTIC_INCOMPLETE$' "$tmp/incomplete.txt"
if grep -Eq 'VALID_APP_STORE_SIGNING_IDENTITY=TRUE|RESULT=DIAGNOSTIC_PASS' "$tmp/incomplete.txt"; then
  echo "RESULT=INCOMPLETE_RUN_EMITTED_SUCCESS"
  exit 1
fi

if diagnostic_terminal_result 9 true false >"$tmp/nonzero.txt"; then
  echo "RESULT=NONZERO_RUN_ACCEPTED"
  exit 1
fi
grep -q '^RESULT=DIAGNOSTIC_INCOMPLETE$' "$tmp/nonzero.txt"

if diagnostic_terminal_result 0 true true >"$tmp/cleanup-failure.txt"; then
  echo "RESULT=CLEANUP_FAILURE_ACCEPTED"
  exit 1
fi
grep -q '^CLEANUP=FAIL$' "$tmp/cleanup-failure.txt"
if grep -Eq 'VALID_APP_STORE_SIGNING_IDENTITY=TRUE|RESULT=DIAGNOSTIC_PASS' "$tmp/cleanup-failure.txt"; then
  echo "RESULT=CLEANUP_FAILURE_EMITTED_SUCCESS"
  exit 1
fi

if ! diagnostic_terminal_result 0 true false >"$tmp/complete.txt"; then
  echo "RESULT=COMPLETED_RUN_REJECTED"
  exit 1
fi
grep -q '^CLEANUP=PASS$' "$tmp/complete.txt"
grep -q '^VALID_APP_STORE_SIGNING_IDENTITY=TRUE$' "$tmp/complete.txt"
[[ "$(tail -n 1 "$tmp/complete.txt")" == "RESULT=DIAGNOSTIC_PASS" ]]

test_count=$((test_count + 4))
echo "SYNTHETIC_TERMINAL_GUARD=PASS"
echo "TOTAL=$test_count PASS=$test_count FAIL=0"
 "$tmp/$mode-reencode.log"
  grep -q '^PKCS12_REENCODE_CIPHER=PBE-SHA1-3DES

  active_keychain="$tmp/$mode.keychain-db"
  if ! security create-keychain -p "$keychain_password" "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_CREATE_FAILED"
    exit 1
  fi
  if ! security set-keychain-settings -lut 300 "$active_keychain" >/dev/null 2>&1 ||
     ! security unlock-keychain -p "$keychain_password" "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_SETUP_FAILED"
    exit 1
  fi
  if ! security import "$compat_path" -k "$active_keychain" -P "$IOS_P12_TEMP_PASSWORD" \
       -T /usr/bin/codesign -T /usr/bin/security >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_IMPORT_FAILED"
    exit 1
  fi
  unset IOS_P12_TEMP_PASSWORD
  if ! security set-key-partition-list -S apple-tool:,apple: -k "$keychain_password" \
       "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEY_PERMISSION_FAILED"
    exit 1
  fi
  expected_identity="$("$OPENSSL_BIN" x509 -in "$tmp/fixture-cert.pem" -noout -fingerprint -sha1 |
    sed 's/.*=//' | tr -d ':' | tr '[:lower:]' '[:upper:]')"
  certificate_output="$(security find-certificate -a -Z "$active_keychain" 2>/dev/null || true)"
  identity_output="$(security find-identity -p codesigning "$active_keychain" 2>/dev/null || true)"
  if [[ ! "$expected_identity" =~ ^[A-F0-9]{40}$ ]] ||
     ! grep -Fqi "$expected_identity" <<<"$certificate_output" ||
     ! grep -Fqi "$expected_identity" <<<"$identity_output"; then
    echo "RESULT=SYNTHETIC_IDENTITY_MISMATCH"
    exit 1
  fi
  test_count=$((test_count + 1))

  printf 'int main(void) { return 0; }\n' > "$tmp/$mode-smoke.c"
  if ! /usr/bin/clang -Werror -o "$tmp/$mode-smoke" "$tmp/$mode-smoke.c" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_CODESIGN_FIXTURE_BUILD_FAILED"
    exit 1
  fi
  if ! /usr/bin/codesign --force --sign "$expected_identity" --keychain "$active_keychain" \
       --timestamp=none "$tmp/$mode-smoke" >/dev/null 2>&1 ||
     ! /usr/bin/codesign --verify --strict --verbose=0 "$tmp/$mode-smoke" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_CODESIGN_SMOKE_FAILED"
    exit 1
  fi
  echo "SYNTHETIC_PKCS12_${mode}_KEYCHAIN_IMPORT=PASS"
  echo "SYNTHETIC_PKCS12_${mode}_CODESIGN=PASS"
  test_count=$((test_count + 1))
  cleanup_keychain
  if [[ "$cleanup_failed" == "true" ]]; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_CLEANUP_FAILED"
    exit 1
  fi
done

if diagnostic_terminal_result 0 false false >"$tmp/incomplete.txt"; then
  echo "RESULT=INCOMPLETE_RUN_ACCEPTED"
  exit 1
fi
grep -q '^CLEANUP=PASS$' "$tmp/incomplete.txt"
grep -q '^RESULT=DIAGNOSTIC_INCOMPLETE$' "$tmp/incomplete.txt"
if grep -Eq 'VALID_APP_STORE_SIGNING_IDENTITY=TRUE|RESULT=DIAGNOSTIC_PASS' "$tmp/incomplete.txt"; then
  echo "RESULT=INCOMPLETE_RUN_EMITTED_SUCCESS"
  exit 1
fi

if diagnostic_terminal_result 9 true false >"$tmp/nonzero.txt"; then
  echo "RESULT=NONZERO_RUN_ACCEPTED"
  exit 1
fi
grep -q '^RESULT=DIAGNOSTIC_INCOMPLETE$' "$tmp/nonzero.txt"

if diagnostic_terminal_result 0 true true >"$tmp/cleanup-failure.txt"; then
  echo "RESULT=CLEANUP_FAILURE_ACCEPTED"
  exit 1
fi
grep -q '^CLEANUP=FAIL$' "$tmp/cleanup-failure.txt"
if grep -Eq 'VALID_APP_STORE_SIGNING_IDENTITY=TRUE|RESULT=DIAGNOSTIC_PASS' "$tmp/cleanup-failure.txt"; then
  echo "RESULT=CLEANUP_FAILURE_EMITTED_SUCCESS"
  exit 1
fi

if ! diagnostic_terminal_result 0 true false >"$tmp/complete.txt"; then
  echo "RESULT=COMPLETED_RUN_REJECTED"
  exit 1
fi
grep -q '^CLEANUP=PASS$' "$tmp/complete.txt"
grep -q '^VALID_APP_STORE_SIGNING_IDENTITY=TRUE$' "$tmp/complete.txt"
[[ "$(tail -n 1 "$tmp/complete.txt")" == "RESULT=DIAGNOSTIC_PASS" ]]

test_count=$((test_count + 4))
echo "SYNTHETIC_TERMINAL_GUARD=PASS"
echo "TOTAL=$test_count PASS=$test_count FAIL=0"
 "$tmp/$mode-reencode.log"
  grep -q '^PKCS12_REENCODE_MAC=SHA1

  active_keychain="$tmp/$mode.keychain-db"
  if ! security create-keychain -p "$keychain_password" "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_CREATE_FAILED"
    exit 1
  fi
  if ! security set-keychain-settings -lut 300 "$active_keychain" >/dev/null 2>&1 ||
     ! security unlock-keychain -p "$keychain_password" "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_SETUP_FAILED"
    exit 1
  fi
  if ! security import "$compat_path" -k "$active_keychain" -P "$IOS_P12_TEMP_PASSWORD" \
       -T /usr/bin/codesign -T /usr/bin/security >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_IMPORT_FAILED"
    exit 1
  fi
  unset IOS_P12_TEMP_PASSWORD
  if ! security set-key-partition-list -S apple-tool:,apple: -k "$keychain_password" \
       "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEY_PERMISSION_FAILED"
    exit 1
  fi
  expected_identity="$("$OPENSSL_BIN" x509 -in "$tmp/fixture-cert.pem" -noout -fingerprint -sha1 |
    sed 's/.*=//' | tr -d ':' | tr '[:lower:]' '[:upper:]')"
  certificate_output="$(security find-certificate -a -Z "$active_keychain" 2>/dev/null || true)"
  identity_output="$(security find-identity -p codesigning "$active_keychain" 2>/dev/null || true)"
  if [[ ! "$expected_identity" =~ ^[A-F0-9]{40}$ ]] ||
     ! grep -Fqi "$expected_identity" <<<"$certificate_output" ||
     ! grep -Fqi "$expected_identity" <<<"$identity_output"; then
    echo "RESULT=SYNTHETIC_IDENTITY_MISMATCH"
    exit 1
  fi
  test_count=$((test_count + 1))

  printf 'int main(void) { return 0; }\n' > "$tmp/$mode-smoke.c"
  if ! /usr/bin/clang -Werror -o "$tmp/$mode-smoke" "$tmp/$mode-smoke.c" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_CODESIGN_FIXTURE_BUILD_FAILED"
    exit 1
  fi
  if ! /usr/bin/codesign --force --sign "$expected_identity" --keychain "$active_keychain" \
       --timestamp=none "$tmp/$mode-smoke" >/dev/null 2>&1 ||
     ! /usr/bin/codesign --verify --strict --verbose=0 "$tmp/$mode-smoke" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_CODESIGN_SMOKE_FAILED"
    exit 1
  fi
  echo "SYNTHETIC_PKCS12_${mode}_KEYCHAIN_IMPORT=PASS"
  echo "SYNTHETIC_PKCS12_${mode}_CODESIGN=PASS"
  test_count=$((test_count + 1))
  cleanup_keychain
  if [[ "$cleanup_failed" == "true" ]]; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_CLEANUP_FAILED"
    exit 1
  fi
done

if diagnostic_terminal_result 0 false false >"$tmp/incomplete.txt"; then
  echo "RESULT=INCOMPLETE_RUN_ACCEPTED"
  exit 1
fi
grep -q '^CLEANUP=PASS$' "$tmp/incomplete.txt"
grep -q '^RESULT=DIAGNOSTIC_INCOMPLETE$' "$tmp/incomplete.txt"
if grep -Eq 'VALID_APP_STORE_SIGNING_IDENTITY=TRUE|RESULT=DIAGNOSTIC_PASS' "$tmp/incomplete.txt"; then
  echo "RESULT=INCOMPLETE_RUN_EMITTED_SUCCESS"
  exit 1
fi

if diagnostic_terminal_result 9 true false >"$tmp/nonzero.txt"; then
  echo "RESULT=NONZERO_RUN_ACCEPTED"
  exit 1
fi
grep -q '^RESULT=DIAGNOSTIC_INCOMPLETE$' "$tmp/nonzero.txt"

if diagnostic_terminal_result 0 true true >"$tmp/cleanup-failure.txt"; then
  echo "RESULT=CLEANUP_FAILURE_ACCEPTED"
  exit 1
fi
grep -q '^CLEANUP=FAIL$' "$tmp/cleanup-failure.txt"
if grep -Eq 'VALID_APP_STORE_SIGNING_IDENTITY=TRUE|RESULT=DIAGNOSTIC_PASS' "$tmp/cleanup-failure.txt"; then
  echo "RESULT=CLEANUP_FAILURE_EMITTED_SUCCESS"
  exit 1
fi

if ! diagnostic_terminal_result 0 true false >"$tmp/complete.txt"; then
  echo "RESULT=COMPLETED_RUN_REJECTED"
  exit 1
fi
grep -q '^CLEANUP=PASS$' "$tmp/complete.txt"
grep -q '^VALID_APP_STORE_SIGNING_IDENTITY=TRUE$' "$tmp/complete.txt"
[[ "$(tail -n 1 "$tmp/complete.txt")" == "RESULT=DIAGNOSTIC_PASS" ]]

test_count=$((test_count + 4))
echo "SYNTHETIC_TERMINAL_GUARD=PASS"
echo "TOTAL=$test_count PASS=$test_count FAIL=0"
 "$tmp/$mode-reencode.log"
  grep -q '^PKCS12_REENCODE_ITERATIONS=200000

  active_keychain="$tmp/$mode.keychain-db"
  if ! security create-keychain -p "$keychain_password" "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_CREATE_FAILED"
    exit 1
  fi
  if ! security set-keychain-settings -lut 300 "$active_keychain" >/dev/null 2>&1 ||
     ! security unlock-keychain -p "$keychain_password" "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_SETUP_FAILED"
    exit 1
  fi
  if ! security import "$compat_path" -k "$active_keychain" -P "$IOS_P12_TEMP_PASSWORD" \
       -T /usr/bin/codesign -T /usr/bin/security >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_IMPORT_FAILED"
    exit 1
  fi
  unset IOS_P12_TEMP_PASSWORD
  if ! security set-key-partition-list -S apple-tool:,apple: -k "$keychain_password" \
       "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEY_PERMISSION_FAILED"
    exit 1
  fi
  expected_identity="$("$OPENSSL_BIN" x509 -in "$tmp/fixture-cert.pem" -noout -fingerprint -sha1 |
    sed 's/.*=//' | tr -d ':' | tr '[:lower:]' '[:upper:]')"
  certificate_output="$(security find-certificate -a -Z "$active_keychain" 2>/dev/null || true)"
  identity_output="$(security find-identity -p codesigning "$active_keychain" 2>/dev/null || true)"
  if [[ ! "$expected_identity" =~ ^[A-F0-9]{40}$ ]] ||
     ! grep -Fqi "$expected_identity" <<<"$certificate_output" ||
     ! grep -Fqi "$expected_identity" <<<"$identity_output"; then
    echo "RESULT=SYNTHETIC_IDENTITY_MISMATCH"
    exit 1
  fi
  test_count=$((test_count + 1))

  printf 'int main(void) { return 0; }\n' > "$tmp/$mode-smoke.c"
  if ! /usr/bin/clang -Werror -o "$tmp/$mode-smoke" "$tmp/$mode-smoke.c" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_CODESIGN_FIXTURE_BUILD_FAILED"
    exit 1
  fi
  if ! /usr/bin/codesign --force --sign "$expected_identity" --keychain "$active_keychain" \
       --timestamp=none "$tmp/$mode-smoke" >/dev/null 2>&1 ||
     ! /usr/bin/codesign --verify --strict --verbose=0 "$tmp/$mode-smoke" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_CODESIGN_SMOKE_FAILED"
    exit 1
  fi
  echo "SYNTHETIC_PKCS12_${mode}_KEYCHAIN_IMPORT=PASS"
  echo "SYNTHETIC_PKCS12_${mode}_CODESIGN=PASS"
  test_count=$((test_count + 1))
  cleanup_keychain
  if [[ "$cleanup_failed" == "true" ]]; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_CLEANUP_FAILED"
    exit 1
  fi
done

if diagnostic_terminal_result 0 false false >"$tmp/incomplete.txt"; then
  echo "RESULT=INCOMPLETE_RUN_ACCEPTED"
  exit 1
fi
grep -q '^CLEANUP=PASS$' "$tmp/incomplete.txt"
grep -q '^RESULT=DIAGNOSTIC_INCOMPLETE$' "$tmp/incomplete.txt"
if grep -Eq 'VALID_APP_STORE_SIGNING_IDENTITY=TRUE|RESULT=DIAGNOSTIC_PASS' "$tmp/incomplete.txt"; then
  echo "RESULT=INCOMPLETE_RUN_EMITTED_SUCCESS"
  exit 1
fi

if diagnostic_terminal_result 9 true false >"$tmp/nonzero.txt"; then
  echo "RESULT=NONZERO_RUN_ACCEPTED"
  exit 1
fi
grep -q '^RESULT=DIAGNOSTIC_INCOMPLETE$' "$tmp/nonzero.txt"

if diagnostic_terminal_result 0 true true >"$tmp/cleanup-failure.txt"; then
  echo "RESULT=CLEANUP_FAILURE_ACCEPTED"
  exit 1
fi
grep -q '^CLEANUP=FAIL$' "$tmp/cleanup-failure.txt"
if grep -Eq 'VALID_APP_STORE_SIGNING_IDENTITY=TRUE|RESULT=DIAGNOSTIC_PASS' "$tmp/cleanup-failure.txt"; then
  echo "RESULT=CLEANUP_FAILURE_EMITTED_SUCCESS"
  exit 1
fi

if ! diagnostic_terminal_result 0 true false >"$tmp/complete.txt"; then
  echo "RESULT=COMPLETED_RUN_REJECTED"
  exit 1
fi
grep -q '^CLEANUP=PASS$' "$tmp/complete.txt"
grep -q '^VALID_APP_STORE_SIGNING_IDENTITY=TRUE$' "$tmp/complete.txt"
[[ "$(tail -n 1 "$tmp/complete.txt")" == "RESULT=DIAGNOSTIC_PASS" ]]

test_count=$((test_count + 4))
echo "SYNTHETIC_TERMINAL_GUARD=PASS"
echo "TOTAL=$test_count PASS=$test_count FAIL=0"
 "$tmp/$mode-reencode.log"
  if grep -Fq "$fixture_password" "$tmp/$mode-reencode.log" ||
     grep -Eq 'BEGIN (RSA |EC |ENCRYPTED )?PRIVATE KEY|BEGIN CERTIFICATE' "$tmp/$mode-reencode.log"; then
    echo "RESULT=SYNTHETIC_REENCODE_OUTPUT_LEAK"
    exit 1
  fi
  [[ "$(stat -f '%Lp' "$compat_work")" == "700" ]]
  [[ "$(stat -f '%Lp' "$compat_work/source-key.pem")" == "600" ]]
  [[ "$(stat -f '%Lp' "$compat_path")" == "600" ]]
  test_count=$((test_count + 1))

  active_keychain="$tmp/$mode.keychain-db"
  if ! security create-keychain -p "$keychain_password" "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_CREATE_FAILED"
    exit 1
  fi
  if ! security set-keychain-settings -lut 300 "$active_keychain" >/dev/null 2>&1 ||
     ! security unlock-keychain -p "$keychain_password" "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_SETUP_FAILED"
    exit 1
  fi
  if ! security import "$compat_path" -k "$active_keychain" -P "$IOS_P12_TEMP_PASSWORD" \
       -T /usr/bin/codesign -T /usr/bin/security >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_IMPORT_FAILED"
    exit 1
  fi
  unset IOS_P12_TEMP_PASSWORD
  if ! security set-key-partition-list -S apple-tool:,apple: -k "$keychain_password" \
       "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEY_PERMISSION_FAILED"
    exit 1
  fi
  expected_identity="$("$OPENSSL_BIN" x509 -in "$tmp/fixture-cert.pem" -noout -fingerprint -sha1 |
    sed 's/.*=//' | tr -d ':' | tr '[:lower:]' '[:upper:]')"
  certificate_output="$(security find-certificate -a -Z "$active_keychain" 2>/dev/null || true)"
  identity_output="$(security find-identity -p codesigning "$active_keychain" 2>/dev/null || true)"
  if [[ ! "$expected_identity" =~ ^[A-F0-9]{40}$ ]] ||
     ! grep -Fqi "$expected_identity" <<<"$certificate_output" ||
     ! grep -Fqi "$expected_identity" <<<"$identity_output"; then
    echo "RESULT=SYNTHETIC_IDENTITY_MISMATCH"
    exit 1
  fi
  test_count=$((test_count + 1))

  printf 'int main(void) { return 0; }\n' > "$tmp/$mode-smoke.c"
  if ! /usr/bin/clang -Werror -o "$tmp/$mode-smoke" "$tmp/$mode-smoke.c" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_CODESIGN_FIXTURE_BUILD_FAILED"
    exit 1
  fi
  if ! /usr/bin/codesign --force --sign "$expected_identity" --keychain "$active_keychain" \
       --timestamp=none "$tmp/$mode-smoke" >/dev/null 2>&1 ||
     ! /usr/bin/codesign --verify --strict --verbose=0 "$tmp/$mode-smoke" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_CODESIGN_SMOKE_FAILED"
    exit 1
  fi
  echo "SYNTHETIC_PKCS12_${mode}_KEYCHAIN_IMPORT=PASS"
  echo "SYNTHETIC_PKCS12_${mode}_CODESIGN=PASS"
  test_count=$((test_count + 1))
  cleanup_keychain
  if [[ "$cleanup_failed" == "true" ]]; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_CLEANUP_FAILED"
    exit 1
  fi
done

if diagnostic_terminal_result 0 false false >"$tmp/incomplete.txt"; then
  echo "RESULT=INCOMPLETE_RUN_ACCEPTED"
  exit 1
fi
grep -q '^CLEANUP=PASS$' "$tmp/incomplete.txt"
grep -q '^RESULT=DIAGNOSTIC_INCOMPLETE$' "$tmp/incomplete.txt"
if grep -Eq 'VALID_APP_STORE_SIGNING_IDENTITY=TRUE|RESULT=DIAGNOSTIC_PASS' "$tmp/incomplete.txt"; then
  echo "RESULT=INCOMPLETE_RUN_EMITTED_SUCCESS"
  exit 1
fi

if diagnostic_terminal_result 9 true false >"$tmp/nonzero.txt"; then
  echo "RESULT=NONZERO_RUN_ACCEPTED"
  exit 1
fi
grep -q '^RESULT=DIAGNOSTIC_INCOMPLETE$' "$tmp/nonzero.txt"

if diagnostic_terminal_result 0 true true >"$tmp/cleanup-failure.txt"; then
  echo "RESULT=CLEANUP_FAILURE_ACCEPTED"
  exit 1
fi
grep -q '^CLEANUP=FAIL$' "$tmp/cleanup-failure.txt"
if grep -Eq 'VALID_APP_STORE_SIGNING_IDENTITY=TRUE|RESULT=DIAGNOSTIC_PASS' "$tmp/cleanup-failure.txt"; then
  echo "RESULT=CLEANUP_FAILURE_EMITTED_SUCCESS"
  exit 1
fi

if ! diagnostic_terminal_result 0 true false >"$tmp/complete.txt"; then
  echo "RESULT=COMPLETED_RUN_REJECTED"
  exit 1
fi
grep -q '^CLEANUP=PASS$' "$tmp/complete.txt"
grep -q '^VALID_APP_STORE_SIGNING_IDENTITY=TRUE$' "$tmp/complete.txt"
[[ "$(tail -n 1 "$tmp/complete.txt")" == "RESULT=DIAGNOSTIC_PASS" ]]

test_count=$((test_count + 4))
echo "SYNTHETIC_TERMINAL_GUARD=PASS"
echo "TOTAL=$test_count PASS=$test_count FAIL=0"
