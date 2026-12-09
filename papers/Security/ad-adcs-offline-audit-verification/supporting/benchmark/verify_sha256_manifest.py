#!/usr/bin/env python3
"""Verify or generate normalized-text SHA-256 digests for benchmark artifacts."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
NORMALIZATION = "CRLF and CR line endings normalized to LF before hashing"
DEFAULT_MANIFEST = "sha256-manifest.json"
TRACKED_FILES = (
    "METHOD.md",
    "harness/AD-Auditors.Verification.Tests.ps1",
    "harness/generate_csr_fixtures.py",
    "fixtures/csr/synth_ecc_p256_valid.req",
    "fixtures/csr/synth_ecc_p384_valid.req",
    "fixtures/csr/synth_multi_san_wildcard.req",
    "fixtures/csr/synth_rsa2048_sha1.req",
    "fixtures/csr/synth_rsa2048_valid.req",
    "fixtures/csr/synth_rsa3072_valid.req",
    "fixtures/csr/synth_tampered_sig_valid_asn1.req",
    "fixtures/csr/synth_upn_san_spoof.req",
    "fixtures/snapshots/corp-ad-gpo-compliant.json",
    "fixtures/snapshots/corp-ad-gpo-failing.json",
    "fixtures/snapshots/corp-ad-gpo-invalid-secret.json",
    "fixtures/snapshots/corp-ad-gpo-partial.json",
    "fixtures/snapshots/corp-ad-gpo-password-policy.json",
    "logs/part-a-csr-allowlist-rejected.json",
    "logs/part-a-csr-results-patched.json",
    "logs/part-a-csr-results.json",
    "logs/part-a-existing-pester.txt",
    "logs/part-a-pr1-adversarial.txt",
    "logs/part-a-pr1-pester.txt",
    "logs/part-a-pr1-python.txt",
    "logs/part-b-patched-pester.txt",
    "logs/part-b-patched-pester.xml",
    "logs/part-b-patched-telemetry.json",
    "logs/part-b-pester.txt",
    "logs/part-b-pester.xml",
    "logs/part-b-pr4-adversarial.txt",
    "logs/part-b-pr4-pester.txt",
    "logs/part-b-telemetry.json",
    "logs/part-c-corp-ad-gpo-compliant.stderr.json",
    "logs/part-c-corp-ad-gpo-compliant.stdout.json",
    "logs/part-c-corp-ad-gpo-failing.stderr.json",
    "logs/part-c-corp-ad-gpo-failing.stdout.json",
    "logs/part-c-corp-ad-gpo-invalid-secret.stderr.json",
    "logs/part-c-corp-ad-gpo-invalid-secret.stdout.json",
    "logs/part-c-corp-ad-gpo-partial.stderr.json",
    "logs/part-c-corp-ad-gpo-partial.stdout.json",
    "logs/part-c-corp-ad-gpo-password-policy.stderr.json",
    "logs/part-c-corp-ad-gpo-password-policy.stdout.json",
    "logs/part-c-patched-summary.json",
    "logs/part-c-summary.json",
)


def normalized_bytes(path: Path) -> bytes:
    """Normalize CRLF and bare CR line endings to LF before hashing."""
    return path.read_bytes().replace(b"\r\n", b"\n").replace(b"\r", b"\n")


def generate_manifest(manifest_rel: Path) -> int:
    if manifest_rel.is_absolute():
        raise ValueError("Manifest path must be relative to benchmark directory")
    manifest_path = (HERE / manifest_rel).resolve()
    if HERE not in manifest_path.parents:
        raise ValueError("Manifest path must reside inside benchmark directory")

    entries: list[dict[str, str]] = []
    for rel in TRACKED_FILES:
        target = (HERE / rel).resolve()
        if not target.is_file():
            raise FileNotFoundError(f"Tracked benchmark artifact missing: {rel}")
        digest = hashlib.sha256(normalized_bytes(target)).hexdigest()
        entries.append({"path": rel, "sha256": digest})

    payload = {
        "hash_algorithm": "SHA-256",
        "hash_normalization": NORMALIZATION,
        "files": entries,
    }
    manifest_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"Wrote {len(entries)} normalized-text SHA-256 digests to {manifest_path.name}.")
    return 0


def verify_manifest(manifest_rel: Path) -> int:
    if manifest_rel.is_absolute():
        raise ValueError("Manifest path must be relative to benchmark directory")
    manifest_path = (HERE / manifest_rel).resolve()
    if HERE not in manifest_path.parents or not manifest_path.is_file():
        raise ValueError(f"Manifest file not found inside benchmark directory: {manifest_rel}")

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("hash_algorithm") != "SHA-256":
        raise ValueError("Unsupported hash_algorithm in manifest")
    if manifest.get("hash_normalization") != NORMALIZATION:
        raise ValueError("Unsupported hash_normalization in manifest")

    entries = manifest.get("files")
    if not isinstance(entries, list) or not entries:
        raise ValueError("Manifest files list is missing or empty")

    checked = 0
    for item in entries:
        if not isinstance(item, dict) or not isinstance(item.get("path"), str):
            raise ValueError("Manifest entry missing string 'path'")
        rel = item["path"]
        expected = item.get("sha256")
        candidate = (HERE / rel).resolve()
        if candidate == manifest_path or HERE not in candidate.parents:
            raise ValueError(f"Manifest path escapes benchmark package: {rel!r}")
        if not candidate.is_file():
            raise ValueError(f"Missing manifest file: {rel}")
        if not isinstance(expected, str) or not re.fullmatch(r"[0-9a-f]{64}", expected):
            raise ValueError(f"Invalid SHA-256 hex digest for {rel}")
        actual = hashlib.sha256(normalized_bytes(candidate)).hexdigest()
        if actual != expected:
            raise ValueError(f"SHA-256 mismatch for {rel}: expected {expected}, got {actual}")
        checked += 1

    print(f"Verified {checked} files in {manifest_path.name} using normalized-text SHA-256.")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=Path(DEFAULT_MANIFEST))
    parser.add_argument("--write", action="store_true", help="Regenerate the manifest")
    args = parser.parse_args()
    try:
        if args.write:
            return generate_manifest(args.manifest)
        return verify_manifest(args.manifest)
    except (OSError, UnicodeError, json.JSONDecodeError, ValueError) as exc:
        print(f"SHA-256 manifest error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
