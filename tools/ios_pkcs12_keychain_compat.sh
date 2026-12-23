#!/usr/bin/env bash
# Shared PKCS#12 normalization for the ephemeral macOS signing keychain.
# This file is sourced by workflows; it never changes source signing assets.

_ios_pkcs12_compat_fail() {
  local stage="$1"
  echo "PKCS12_REENCODE=FAIL"
  echo "PKCS12_REENCODE_STAGE=$stage"
  unset IOS_P12_TEMP_PASSWORD
  return 1
}

_ios_pkcs12_compat_source() {
  local parse_mode="$1"
  shift
  case "$parse_mode" in
    standard) "${OPENSSL_BIN:-openssl}" pkcs12 "$@" ;;
    legacy) "${OPENSSL_BIN:-openssl}" pkcs12 -legacy "$@" ;;
    *) return 64 ;;
  esac
}

ios_clear_pkcs12_compat_secrets() {
  unset IOS_P12_SOURCE_PASSWORD IOS_P12_TEMP_PASSWORD
}

ios_reencode_pkcs12_for_keychain() {
  if [[ "$#" -ne 4 ]]; then
    _ios_pkcs12_compat_fail INVALID_ARGUMENTS
    return 1
  fi

  local source_path="$1"
  local output_path="$2"
  local work_dir="$3"
  local owner_marker="$4"
  local openssl_bin="${OPENSSL_BIN:-openssl}"
  local key_path="$work_dir/source-key.pem"
  local leaf_path="$work_dir/source-leaf.pem"
  local chain_path="$work_dir/source-chain.pem"
  local verified_key="$work_dir/verified-key.pem"
  local verified_leaf="$work_dir/verified-leaf.pem"
  local source_cert_hash=""
  local output_cert_hash=""
  local cert_public_hash=""
  local key_public_hash=""
  local verified_key_hash=""
  local p12_info="$work_dir/source-p12-info.txt"
  local -a export_args

  if [[ -z "${IOS_P12_SOURCE_PASSWORD:-}" ]]; then
    _ios_pkcs12_compat_fail SOURCE_PASSWORD_MISSING
    return 1
  fi
  if [[ ! -x "$openssl_bin" || ! -s "$source_path" ]]; then
    _ios_pkcs12_compat_fail SOURCE_OR_OPENSSL_INVALID
    return 1
  fi
  if [[ -e "$work_dir" || -e "$output_path" ]]; then
    _ios_pkcs12_compat_fail TEMPORARY_PATH_ALREADY_EXISTS
    return 1
  fi

  umask 077
  if ! mkdir -m 700 "$work_dir"; then
    _ios_pkcs12_compat_fail TEMPORARY_DIRECTORY_CREATE
    return 1
  fi
  if ! printf '%s\n' "$owner_marker" > "$work_dir/.workflow-owned-temp"; then
    _ios_pkcs12_compat_fail OWNERSHIP_MARKER_CREATE
    return 1
  fi
  chmod 600 "$work_dir/.workflow-owned-temp"

  IOS_P12_TEMP_PASSWORD="$("$openssl_bin" rand -hex 32 2>/dev/null)" || IOS_P12_TEMP_PASSWORD=""
  if [[ ! "$IOS_P12_TEMP_PASSWORD" =~ ^[A-Fa-f0-9]{64}$ ]]; then
    _ios_pkcs12_compat_fail TEMPORARY_PASSWORD_GENERATION
    return 1
  fi
  export IOS_P12_TEMP_PASSWORD

  local source_parse_mode=standard
  if ! _ios_pkcs12_compat_source "$source_parse_mode" -in "$source_path" \
       -passin env:IOS_P12_SOURCE_PASSWORD -info -noout > "$p12_info" 2>&1; then
    source_parse_mode=legacy
    if ! _ios_pkcs12_compat_source "$source_parse_mode" -in "$source_path" \
         -passin env:IOS_P12_SOURCE_PASSWORD -info -noout > "$p12_info" 2>&1; then
      _ios_pkcs12_compat_fail SOURCE_PACKAGE_PARSE
      return 1
    fi
  fi
  if ! _ios_pkcs12_compat_source "$source_parse_mode" -in "$source_path" \
      -passin env:IOS_P12_SOURCE_PASSWORD -nocerts -nodes -out "$key_path" >/dev/null 2>&1; then
    _ios_pkcs12_compat_fail SOURCE_PRIVATE_KEY_EXTRACTION
    return 1
  fi
  if ! _ios_pkcs12_compat_source "$source_parse_mode" -in "$source_path" \
      -passin env:IOS_P12_SOURCE_PASSWORD -clcerts -nokeys -out "$leaf_path" >/dev/null 2>&1; then
    _ios_pkcs12_compat_fail SOURCE_CERTIFICATE_EXTRACTION
    return 1
  fi
  if ! _ios_pkcs12_compat_source "$source_parse_mode" -in "$source_path" \
      -passin env:IOS_P12_SOURCE_PASSWORD -cacerts -nokeys -out "$chain_path" >/dev/null 2>&1; then
    _ios_pkcs12_compat_fail SOURCE_CHAIN_EXTRACTION
    return 1
  fi
  echo "PKCS12_SOURCE_PARSE_MODE=$source_parse_mode"

  local leaf_count
  leaf_count="$(grep -c -- '-----BEGIN CERTIFICATE-----' "$leaf_path" || true)"
  if [[ "$leaf_count" != "1" || ! -s "$key_path" ]]; then
    _ios_pkcs12_compat_fail SOURCE_IDENTITY_CONTENT_INVALID
    return 1
  fi
  chmod 600 "$key_path" "$leaf_path" "$chain_path"

  source_cert_hash="$("$openssl_bin" x509 -in "$leaf_path" -outform DER 2>/dev/null |
    "$openssl_bin" dgst -sha256 2>/dev/null | awk '{print toupper($NF)}')" || source_cert_hash=""
  cert_public_hash="$("$openssl_bin" x509 -in "$leaf_path" -pubkey -noout 2>/dev/null |
    "$openssl_bin" pkey -pubin -outform DER 2>/dev/null |
    "$openssl_bin" dgst -sha256 2>/dev/null | awk '{print toupper($NF)}')" || cert_public_hash=""
  key_public_hash="$("$openssl_bin" pkey -in "$key_path" -pubout -outform DER 2>/dev/null |
    "$openssl_bin" dgst -sha256 2>/dev/null | awk '{print toupper($NF)}')" || key_public_hash=""
  if [[ -z "$source_cert_hash" || -z "$cert_public_hash" || -z "$key_public_hash" ||
        "$cert_public_hash" != "$key_public_hash" ]]; then
    _ios_pkcs12_compat_fail SOURCE_CERTIFICATE_KEY_MISMATCH
    return 1
  fi

  export_args=(pkcs12 -export -inkey "$key_path" -in "$leaf_path"
    -out "$output_path" -passout env:IOS_P12_TEMP_PASSWORD
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 -iter 200000)
  if [[ -s "$chain_path" ]]; then
    export_args+=(-certfile "$chain_path")
  fi
  if ! "$openssl_bin" "${export_args[@]}" >/dev/null 2>&1; then
    _ios_pkcs12_compat_fail REENCODE
    return 1
  fi
  chmod 600 "$output_path"

  if ! "$openssl_bin" pkcs12 -in "$output_path" -passin env:IOS_P12_TEMP_PASSWORD \
      -info -noout > "$work_dir/reencoded-p12-info.txt" 2>&1 ||
     ! "$openssl_bin" pkcs12 -in "$output_path" -passin env:IOS_P12_TEMP_PASSWORD \
      -nocerts -nodes -out "$verified_key" >/dev/null 2>&1 ||
     ! "$openssl_bin" pkcs12 -in "$output_path" -passin env:IOS_P12_TEMP_PASSWORD \
      -clcerts -nokeys -out "$verified_leaf" >/dev/null 2>&1; then
    _ios_pkcs12_compat_fail REENCODED_PACKAGE_VALIDATION
    return 1
  fi
  chmod 600 "$verified_key" "$verified_leaf"
  if ! grep -Eiq 'MAC: sha1, Iteration 200000' "$work_dir/reencoded-p12-info.txt" ||
     ! grep -Eiq 'pbeWithSHA1And3-KeyTripleDES-CBC, Iteration 200000' "$work_dir/reencoded-p12-info.txt"; then
    _ios_pkcs12_compat_fail REENCODED_ALGORITHM_VALIDATION
    return 1
  fi

  output_cert_hash="$("$openssl_bin" x509 -in "$verified_leaf" -outform DER 2>/dev/null |
    "$openssl_bin" dgst -sha256 2>/dev/null | awk '{print toupper($NF)}')" || output_cert_hash=""
  verified_key_hash="$("$openssl_bin" pkey -in "$verified_key" -pubout -outform DER 2>/dev/null |
    "$openssl_bin" dgst -sha256 2>/dev/null | awk '{print toupper($NF)}')" || verified_key_hash=""
  if [[ -z "$output_cert_hash" || "$output_cert_hash" != "$source_cert_hash" ||
        -z "$verified_key_hash" || "$verified_key_hash" != "$cert_public_hash" ]]; then
    _ios_pkcs12_compat_fail REENCODED_IDENTITY_MISMATCH
    return 1
  fi

  echo "PKCS12_REENCODE_CIPHER=PBE-SHA1-3DES"
  echo "PKCS12_REENCODE_MAC=SHA1"
  echo "PKCS12_REENCODE_ITERATIONS=200000"
  echo "PKCS12_REENCODE=PASS"
}
