# Benchmark Method: Offline Verification of AD and AD CS Escalation Auditors

This benchmark package contains the self-contained offline verification harness, synthetic `corp.example.com` fixtures, and sanitized execution logs for Parts A, B, and C across both the audited baseline commits and the post-remediation targets.

## Components

1. **Part A (`PowerShell-PKI-Tools` CSR validation)**
   - Generator: `harness/generate_csr_fixtures.py` (Python 3.11.9, OpenSSL 3.3.1, `cryptography 44.0.1`; generates keys in `tempfile.TemporaryDirectory()` and discards them immediately after signing).
   - Synthetic fixtures (`fixtures/csr/`): 8 deterministic `.req` PEM requests (`synth_rsa2048_valid.req`, `synth_rsa3072_valid.req`, `synth_rsa2048_sha1.req`, `synth_upn_san_spoof.req`, `synth_multi_san_wildcard.req`, `synth_ecc_p256_valid.req`, `synth_ecc_p384_valid.req`, `synth_tampered_sig_valid_asn1.req`), evaluated alongside the 7 fixtures shipped in `Koality-Assured/PowerShell-PKI-Tools`.
   - Logs: `logs/part-a-existing-pester.txt`, `logs/part-a-csr-results.json` (baseline `@bea944f9`), `logs/part-a-csr-results-patched.json` (PR #1 `@be99efc1`), `logs/part-a-csr-allowlist-rejected.json` (PR #1 `-AllowedSignatureAlgorithms` negative test), `logs/part-a-pr1-pester.txt` (`47/47`, `2.6 s`), `logs/part-a-pr1-python.txt` (`5/5`, `6.763 s`), `logs/part-a-pr1-adversarial.txt` (`0` violations, `17.20 s`).

2. **Part B (`powershell-scripts` AD and AD CS escalation auditors)**
   - Harness: `harness/AD-Auditors.Verification.Tests.ps1` (Pester 3.4.0 on Windows PowerShell 5.1.26100.10248).
   - Isolation shims: an in-memory `ActiveDirectory` stub module and `Microsoft.ActiveDirectory.Management.ADAccount` CLR type stub allow all four upstream scripts (`Test-ADCSCertificateTemplates.ps1`, `Test-ADKerberosDelegation.ps1`, `Test-ADAdminSDHolderDrift.ps1`, `Test-DCSyncReplicationRights.ps1`) to execute with zero live domain connectivity.
   - Dual ACL modes: Fidelity Mode constructs real `.NET System.DirectoryServices.ActiveDirectorySecurity` and `ActiveDirectoryAccessRule` objects; Compat-Shimmed Mode attaches `.SecurityIdentifier.Value` so downstream ESC1-ESC4 and AdminSDHolder checks can be evaluated on the baseline commit (`@ced42808`). Setting `$env:AUDIT_EXPECT_PATCHED = '1'` exercises 100% real `.NET` ACLs against PR #4 (`@52d51f83`).
   - Synthetic identities: `corp.example.com` DNs and synthetic domain SID prefix `S-1-5-21-1111111111-2222222222-3333333333-*`.
   - Logs: `logs/part-b-pester.txt`, `logs/part-b-pester.xml`, `logs/part-b-telemetry.json` (baseline, `1.75 s`), `logs/part-b-patched-pester.txt`, `logs/part-b-patched-pester.xml`, `logs/part-b-patched-telemetry.json` (patched PR #4 `@52d51f83`, `1.72 s`), `logs/part-b-pr4-pester.txt` (`72/72`, `4.55 s`), and `logs/part-b-pr4-adversarial.txt` (`0` violations, `31.59 s`).

3. **Part C (`evaluate_ad_gpo_snapshot.py` AD/GPO snapshot evaluator)**
   - Synthetic fixtures (`fixtures/snapshots/`): `corp-ad-gpo-compliant.json`, `corp-ad-gpo-failing.json`, `corp-ad-gpo-partial.json`, `corp-ad-gpo-invalid-secret.json`, and `corp-ad-gpo-password-policy.json`.
   - Logs: `logs/part-c-summary.json`, per-fixture `.stdout.json`/`.stderr.json` captures, and `logs/part-c-patched-summary.json`.

## Integrity Verification

Run `python verify_sha256_manifest.py` from this directory to verify all 43 tracked files against `sha256-manifest.json` using normalized-text SHA-256 (`CRLF` and `CR` normalized to `LF`).
