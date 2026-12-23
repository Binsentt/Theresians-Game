#!/usr/bin/env python3
"""Safely normalize APPSTORE_API_PRIVATE_KEY without logging its contents."""
from __future__ import annotations
import argparse, base64, binascii, os, re, shutil, stat, subprocess, sys, tempfile
from pathlib import Path

BEGIN = b"-----BEGIN PRIVATE KEY-----"
END = b"-----END PRIVATE KEY-----"

def candidates(raw: bytes):
    raw = raw.removeprefix(b"\xef\xbb\xbf")
    yield "RAW_PEM", raw
    if b"\\n" in raw or b"\\r" in raw:
        yield "ESCAPED_NEWLINES", raw.replace(b"\\r\\n", b"\n").replace(b"\\n", b"\n").replace(b"\\r", b"\r")
    compact = re.sub(rb"\s+", b"", raw)
    try:
        decoded = base64.b64decode(compact, validate=True)
    except (ValueError, binascii.Error):
        decoded = b""
    if decoded:
        yield "BASE64_PEM", decoded
        if b"\\n" in decoded or b"\\r" in decoded:
            yield "BASE64_ESCAPED_NEWLINES", decoded.replace(b"\\r\\n", b"\n").replace(b"\\n", b"\n").replace(b"\\r", b"\r")

def pem_candidate(raw: bytes):
    raw = raw.replace(b"\r\n", b"\n").strip()
    if not raw.startswith(BEGIN) or not raw.endswith(END):
        return None
    return raw + b"\n"

def openssl_ok(pem: bytes, openssl: str):
    with tempfile.TemporaryDirectory(prefix="asc-key-check-") as d:
        p = Path(d) / "candidate.p8"
        p.write_bytes(pem)
        p.chmod(0o600)
        return subprocess.run([openssl, "pkey", "-in", str(p), "-noout"],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL, check=False).returncode == 0

def normalize(raw: bytes, openssl: str):
    for label, value in candidates(raw):
        pem = pem_candidate(value)
        if pem is not None and openssl_ok(pem, openssl):
            return label, pem
    return None

def write_key(raw: bytes, dest: Path, openssl: str):
    if dest.exists() or dest.is_symlink():
        return None
    found = normalize(raw, openssl)
    if found is None:
        return None
    label, pem = found
    dest.parent.mkdir(parents=True, exist_ok=True)
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
    fd = os.open(dest, flags, 0o600)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(pem); stream.flush(); os.fsync(stream.fileno())
    except BaseException:
        dest.unlink(missing_ok=True)
        raise
    if not openssl_ok(dest.read_bytes(), openssl):
        dest.unlink(missing_ok=True)
        return None
    return label

def self_test(openssl: str):
    with tempfile.TemporaryDirectory(prefix="asc-key-selftest-") as d:
        key = Path(d) / "synthetic.p8"
        result = subprocess.run([openssl, "genpkey", "-algorithm", "ED25519", "-out", str(key)],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        if result.returncode:
            print("SYNTHETIC_APPSTORE_KEY_TEST=FAIL CASE=FIXTURE_GENERATION"); return 1
        pem = key.read_bytes()
        cases = [
            (pem, "RAW_PEM"),
            (pem.replace(b"\n", b"\r\n"), "RAW_PEM"),
            (pem.decode("ascii").replace("\n", "\\n").encode("ascii"), "ESCAPED_NEWLINES"),
            (base64.b64encode(pem), "BASE64_PEM"),
        ]
        passed = 0
        for data, expected in cases:
            got = normalize(data, openssl)
            passed += int(got is not None and got[0] == expected and got[1] == pem)
        if normalize(b"SYNTHETIC_PRIVATE_KEY_SENTINEL_NOT_A_KEY", openssl) is None:
            passed += 1
        if normalize(b"", openssl) is None:
            passed += 1
        output = Path(d) / "private_keys" / "AuthKey_SYNTHETIC.p8"
        label = write_key(pem, output, openssl)
        if label == "RAW_PEM" and output.exists() and stat.S_IMODE(output.stat().st_mode) == 0o600 and openssl_ok(output.read_bytes(), openssl):
            passed += 1
        total = 7
        if passed == total:
            print(f"SYNTHETIC_APPSTORE_KEY_TEST={passed}/{total} PASS"); return 0
        print(f"SYNTHETIC_APPSTORE_KEY_TEST={passed}/{total} FAIL"); return 1

def main():
    p = argparse.ArgumentParser()
    group = p.add_mutually_exclusive_group(required=True)
    group.add_argument("--self-test", action="store_true")
    group.add_argument("--normalize", action="store_true")
    p.add_argument("--output", type=Path)
    p.add_argument("--openssl", default=os.environ.get("OPENSSL_BIN") or shutil.which("openssl") or "openssl")
    a = p.parse_args()
    if a.self_test:
        return self_test(a.openssl)
    if a.output is None:
        print("APPSTORE_API_KEY_RESULT=FAIL CODE=OUTPUT_PATH_REQUIRED"); return 2
    secret = os.environ.get("APPSTORE_API_PRIVATE_KEY", "")
    if not secret:
        print("APPSTORE_API_KEY_RESULT=FAIL CODE=SECRET_EMPTY"); return 2
    label = write_key(secret.encode("utf-8"), a.output, a.openssl)
    if label is None:
        print("APPSTORE_API_KEY_RESULT=FAIL CODE=PEM_INVALID_OR_UNSUPPORTED"); return 2
    print(f"APPSTORE_API_KEY_FORMAT={label}")
    print("APPSTORE_API_KEY_PARSE=PASS")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())

