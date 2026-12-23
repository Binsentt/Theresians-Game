#!/bin/bash
set -euo pipefail

helper_path="$1"
if [[ -z "$helper_path" ]]; then
  helper_path="tools/ios_pkcs12_keychain_compat.sh"
fi
if [[ ! -f "$helper_path" ]]; then
  echo "RESULT=PKCS12_HELPER_MISSING"
  exit 1
fi

OPENSSL_BIN="$(printenv OPENSSL_BIN || true)"
if [[ -z "$OPENSSL_BIN" ]]; then
  OPENSSL_BIN="openssl"
fi
export OPENSSL_BIN
if ! "$OPENSSL_BIN" version >/dev/null 2>&1; then
  echo "RESULT=OPENSSL_UNAVAILABLE"
  exit 1
fi

tmp="$(mktemp -d)"
active_keychain=""
keychain_state_changed=false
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
  if [[ "$keychain_state_changed" == "true" ]]; then
    if ! security default-keychain -s login.keychain-db >/dev/null 2>&1; then
      cleanup_failed=true
    fi
    if ! security list-keychains -d user -s login.keychain-db >/dev/null 2>&1; then
      cleanup_failed=true
    fi
  fi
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
classify_codesign_failure() {
  local log_path="$1"
  if grep -Eiq 'User interaction is not allowed|errSecAuthFailed|errSecInternalComponent|CSSMERR_CSP_NO_USER_INTERACTION' "$log_path"; then
    echo "KEYCHAIN_PRIVATE_KEY_ACCESS"
  elif grep -Eiq 'no identity found|could not find identity|identity.*not found|specified item could not be found' "$log_path"; then
    echo "SIGNING_IDENTITY_LOOKUP"
  elif grep -Eiq 'CSSMERR_TP_NOT_TRUSTED|not trusted|certificate trust' "$log_path"; then
    echo "CERTIFICATE_TRUST"
  elif grep -Eiq 'resource fork|Finder information|bundle format|detritus' "$log_path"; then
    echo "SIGNABLE_FIXTURE_FORMAT"
  else
    echo "UNCLASSIFIED_CODESIGN_FAILURE"
  fi
}
trap cleanup_test EXIT

# Use only generated, disposable code-signing identities and test passwords.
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

source "$helper_path"
test_count=0

for mode in standard legacy; do
  source_p12="$tmp/$mode.p12"
  info="$tmp/$mode-source-info.txt"
  if [[ "$mode" == "legacy" ]]; then
    if ! "$OPENSSL_BIN" pkcs12 -legacy -in "$source_p12" \
         -passin "pass:$fixture_password" -info -noout >"$info" 2>&1; then
      echo "RESULT=SYNTHETIC_LEGACY_SOURCE_PARSE_FAILED"
      exit 1
    fi
  else
    if ! "$OPENSSL_BIN" pkcs12 -in "$source_p12" \
         -passin "pass:$fixture_password" -info -noout >"$info" 2>&1; then
      echo "RESULT=SYNTHETIC_STANDARD_SOURCE_PARSE_FAILED"
      exit 1
    fi
  fi
  echo "SYNTHETIC_SOURCE=$mode:PASS"
  test_count=$((test_count + 1))

  compat_path="$tmp/$mode-keychain-compatible.p12"
  compat_work="$tmp/$mode-compat-work"
  IOS_P12_SOURCE_PASSWORD="$fixture_password"
  export IOS_P12_SOURCE_PASSWORD
  if ! ios_reencode_pkcs12_for_keychain "$source_p12" "$compat_path" \
       "$compat_work" "synthetic-$mode" >"$tmp/$mode-reencode.log" 2>&1; then
    echo "RESULT=SYNTHETIC_REENCODE_FAILED"
    exit 1
  fi
  unset IOS_P12_SOURCE_PASSWORD
  if [[ ! -s "$compat_path" || ! -d "$compat_work" ]] ||
     ! grep -q '^PKCS12_REENCODE=PASS$' "$tmp/$mode-reencode.log" ||
     ! grep -q '^PKCS12_REENCODE_CIPHER=PBE-SHA1-3DES$' "$tmp/$mode-reencode.log" ||
     ! grep -q '^PKCS12_REENCODE_MAC=SHA1$' "$tmp/$mode-reencode.log" ||
     ! grep -q '^PKCS12_REENCODE_ITERATIONS=200000$' "$tmp/$mode-reencode.log"; then
    echo "RESULT=SYNTHETIC_REENCODE_ASSERTION_FAILED"
    exit 1
  fi
  if grep -Fq "$fixture_password" "$tmp/$mode-reencode.log" ||
     grep -Fq 'BEGIN PRIVATE KEY' "$tmp/$mode-reencode.log" ||
     grep -Fq 'BEGIN CERTIFICATE' "$tmp/$mode-reencode.log"; then
    echo "RESULT=SYNTHETIC_REENCODE_OUTPUT_LEAK"
    exit 1
  fi
  if [[ "$(stat -f '%Lp' "$compat_work")" != "700" ||
        "$(stat -f '%Lp' "$compat_work/source-key.pem")" != "600" ||
        "$(stat -f '%Lp' "$compat_path")" != "600" ]]; then
    echo "RESULT=SYNTHETIC_TEMP_PERMISSION_FAILURE"
    exit 1
  fi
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
  keychain_state_changed=true
  if ! security list-keychains -d user -s "$active_keychain" login.keychain-db >/dev/null 2>&1 ||
     ! security default-keychain -s "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_SEARCH_SETUP_FAILED"
    exit 1
  fi
  if ! security import "$compat_path" -k "$active_keychain" \
       -P "$IOS_P12_TEMP_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security \
       >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_IMPORT_FAILED"
    exit 1
  fi
  unset IOS_P12_TEMP_PASSWORD
  if ! security set-key-partition-list -S apple-tool:,apple: \
       -k "$keychain_password" "$active_keychain" >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_KEY_PERMISSION_FAILED"
    exit 1
  fi
  expected_identity="$("$OPENSSL_BIN" x509 -in "$tmp/fixture-cert.pem" \
    -noout -fingerprint -sha1 | sed 's/.*=//' | tr -d ':' | tr '[:lower:]' '[:upper:]')"
  certificate_output="$(security find-certificate -a -Z "$active_keychain" 2>/dev/null || true)"
  identity_output="$(security find-identity -p codesigning "$active_keychain" 2>/dev/null || true)"
  identity_length="$(printf '%s' "$expected_identity" | wc -c | tr -d '[:space:]')"
  if [[ "$identity_length" != "40" ]] ||
     ! grep -Fqi "$expected_identity" <<<"$certificate_output" ||
     ! grep -Fqi "$expected_identity" <<<"$identity_output"; then
    echo "RESULT=SYNTHETIC_IDENTITY_MISMATCH"
    exit 1
  fi
  test_count=$((test_count + 1))

  cat > "$tmp/$mode-smoke.c" <<'SYNTHETIC_C'
int main(void) { return 0; }
SYNTHETIC_C
  if ! /usr/bin/clang -Werror -o "$tmp/$mode-smoke" "$tmp/$mode-smoke.c" \
       >/dev/null 2>&1; then
    echo "RESULT=SYNTHETIC_CODESIGN_FIXTURE_BUILD_FAILED"
    exit 1
  fi
  if /usr/bin/codesign --force --sign "$expected_identity" \
       --keychain "$active_keychain" --timestamp=none "$tmp/$mode-smoke" \
       >"$tmp/$mode-codesign-sign.log" 2>&1; then
    :
  else
    command_status=$?
    echo "SYNTHETIC_CODESIGN_SIGN=FAIL error_code=$(classify_codesign_failure "$tmp/$mode-codesign-sign.log") exit_code=$command_status"
    echo "RESULT=SYNTHETIC_CODESIGN_SMOKE_FAILED"
    exit 1
  fi
  if /usr/bin/codesign --verify --strict --verbose=0 "$tmp/$mode-smoke" \
       >"$tmp/$mode-codesign-verify.log" 2>&1; then
    :
  else
    command_status=$?
    echo "SYNTHETIC_CODESIGN_VERIFY=FAIL error_code=$(classify_codesign_failure "$tmp/$mode-codesign-verify.log") exit_code=$command_status"
    echo "RESULT=SYNTHETIC_CODESIGN_SMOKE_FAILED"
    exit 1
  fi
  mode_upper="$(printf '%s' "$mode" | tr '[:lower:]' '[:upper:]')"
  printf 'SYNTHETIC_PKCS12_%s_KEYCHAIN_IMPORT=PASS\n' "$mode_upper"
  printf 'SYNTHETIC_PKCS12_%s_CODESIGN=PASS\n' "$mode_upper"
  test_count=$((test_count + 1))
  cleanup_keychain
  if [[ "$cleanup_failed" == "true" ]]; then
    echo "RESULT=SYNTHETIC_KEYCHAIN_CLEANUP_FAILED"
    exit 1
  fi
done

ios_clear_pkcs12_compat_secrets
test_count=$((test_count + 1))
echo "TOTAL=$test_count PASS=$test_count FAIL=0"
