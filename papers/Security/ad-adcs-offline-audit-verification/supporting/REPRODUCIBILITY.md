# Reproducibility Guide

All verification measurements in [`../PAPER.md`](../PAPER.md) execute offline with zero live Active Directory domain controller, Enterprise CA, or KDC connectivity. Every fixture uses synthetic `corp.example.com` identities and synthetic domain SIDs (`S-1-5-21-1111111111-2222222222-3333333333-*`).

## 1. Verify Bundle Integrity

From [`supporting/benchmark/`](./benchmark/):

```powershell
python verify_sha256_manifest.py
```

Expected result: `Verified 43 files in sha256-manifest.json using normalized-text SHA-256.`

## 2. Reproduce Part A (`PowerShell-PKI-Tools` CSR Validation)

**Prerequisites:** Windows PowerShell 5.1 (`CertEnroll.CX509CertificateRequestPkcs10`), Pester 3.4.0, Python 3.11+ with `cryptography`, and OpenSSL 3.3+ (only needed if regenerating `.req` fixtures).

1. Regenerate the 8 synthetic CSRs (optional; pre-generated `.req` files are included in `supporting/benchmark/fixtures/csr/` with ephemeral keys already discarded):

   ```powershell
   python harness/generate_csr_fixtures.py
   ```

2. Run the upstream Pester suite against a checkout of `Koality-Assured/PowerShell-PKI-Tools` (baseline `bea944f9d567c9ee284cc00eba156af5a73e9461` or PR #1 `be99efc12a8985d75a5dd5a7a1ba1663c0303522`):

   ```powershell
   Invoke-Pester -Script "<PowerShell-PKI-Tools-checkout>\tests\Validation.Tests.ps1" -PassThru
   ```

   Baseline (`bea944f9`) produces `Passed: 11 Failed: 0 Skipped: 0`; PR #1 (`be99efc1`) produces `Passed: 16 Failed: 0 Skipped: 0` (within its full `47/47` suite).

3. Evaluate `synth_upn_san_spoof.req` and `synth_rsa2048_valid.req` directly against `Validation/Test-CsrRequest.ps1`:

   - **Baseline (`bea944f9`):** uses `-RequireSan -DisallowWildcardSan -AsJson` (neither `-Strict` nor `-DisallowUpnSan` exists at `bea944f9`):

     ```powershell
     & "<PowerShell-PKI-Tools-baseline>\Validation\Test-CsrRequest.ps1" -Path "fixtures\csr\synth_upn_san_spoof.req" -RequireSan -DisallowWildcardSan -AsJson
     & "<PowerShell-PKI-Tools-baseline>\Validation\Test-CsrRequest.ps1" -Path "fixtures\csr\synth_rsa2048_valid.req" -AllowedSignatureAlgorithms @("sha384RSA","sha384ECDSA") -AsJson
     ```

     On `bea944f9`, both return `IsValid: true` (UPN SAN spoofing is accepted and `-AllowedSignatureAlgorithms` is ignored).

   - **PR #1 (`be99efc1`):** adds `-Strict` and `-DisallowUpnSan`, and enforces `-AllowedSignatureAlgorithms`:

     ```powershell
     & "<PowerShell-PKI-Tools-pr1>\Validation\Test-CsrRequest.ps1" -Path "fixtures\csr\synth_upn_san_spoof.req" -Strict -AsJson
     & "<PowerShell-PKI-Tools-pr1>\Validation\Test-CsrRequest.ps1" -Path "fixtures\csr\synth_upn_san_spoof.req" -DisallowUpnSan -AsJson
     & "<PowerShell-PKI-Tools-pr1>\Validation\Test-CsrRequest.ps1" -Path "fixtures\csr\synth_rsa2048_valid.req" -AllowedSignatureAlgorithms @("sha384RSA","sha384ECDSA") -AsJson
     ```

     On PR #1 (`be99efc1`), all three return `IsValid: false`.

## 3. Reproduce Part B (`powershell-scripts` Offline AD/AD CS Harness)

**Prerequisites:** Windows PowerShell 5.1 and Pester 3.4.0 (no RSAT `ActiveDirectory` module required; the harness injects in-memory module and CLR stubs).

1. **Baseline reproduction** against `Koality-Assured/powershell-scripts@ced428087f10c1f5c655b9f479c2a4abec3eee27`:

   ```powershell
   $env:POWERSHELL_SCRIPTS_ROOT = "<powershell-scripts-baseline-checkout>"
   Remove-Item Env:AUDIT_EXPECT_PATCHED -ErrorAction SilentlyContinue
   $res = Invoke-Pester -Script "harness\AD-Auditors.Verification.Tests.ps1" -PassThru
   ```

   Produces `Passed: 10 Failed: 0` (`1.75 s`), reproducing silent `0`-finding `.SecurityIdentifier` failures (`B1a`, `B15a`), `$templates.Count` StrictMode throw (`B1b`), wrong `0x00010000` vs `0x00000001` ESC1 flag (`B2`, `B2b` missed; `B2c` falsely flagged), wrong enrollment/autoenrollment GUIDs (`...befb`, `...30f7`), `,` vs `-f` computer-filter drop (`B11a-B14`), swapped DCSync GUIDs (`1131f6aa` vs `89e95b76`) and `Deny` ACE false positive (`B17-B20`), and the three shimmed ADCS blind spots (`B4`, `B5`, `B8b`).

2. **Post-remediation Fidelity Mode** against PR #4 (`52d51f83f203f4f80cc7cd784bd4b9bfa9645af2`):

   ```powershell
   $env:POWERSHELL_SCRIPTS_ROOT = "<powershell-scripts-pr4-checkout>"
   $env:AUDIT_EXPECT_PATCHED = "1"
   $res = Invoke-Pester -Script "harness\AD-Auditors.Verification.Tests.ps1" -PassThru
   ```

   Produces `Passed: 10 Failed: 0` (`1.72 s`) with zero ACL shims (100% real `.NET ActiveDirectorySecurity` objects), flagging `PKI-ESC-001` on `0x00000001` (`B2`, `B2b`, `B5`), `PKI-ESC-009` (`B4`), `PKI-ESC-004` (`B8a/b/c`), `SRV-APP01$`, `SRV-RBCD01$`, `AD-SDPROP-001`, and properly classified DCSync grants (`1131f6aa` `High`, `89e95b76` `Medium`), while sparing `ESC1-ClientSanFlagOnly` (`0x00010000` alone) and suppressing the explicit `Deny` ACE (`...-1399`) in `B17-B20`.

## 4. Reproduce Part C (AD/GPO Snapshot Evaluator)

Evaluate the synthetic snapshots in `supporting/benchmark/fixtures/snapshots/` against `evaluate_ad_gpo_snapshot.py`:

```powershell
python <path-to-evaluate_ad_gpo_snapshot.py> --fixture "fixtures\snapshots\corp-ad-gpo-compliant.json" --scope corp.example.com --authorization-note "synthetic-offline-verification" --baseline-profile org-ad-domain-controller-v1 --dry-run --json --pretty
```

Replace the fixture path with `corp-ad-gpo-failing.json` (`exit 1`, `4/8/0`), `corp-ad-gpo-partial.json` (`exit 1`, `4/0/8`), `corp-ad-gpo-invalid-secret.json` (`exit 2`), or `corp-ad-gpo-password-policy.json` (`exit 0`, `12/0/0` on the patched evaluator).
