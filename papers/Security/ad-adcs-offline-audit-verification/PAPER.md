# Deterministic Offline Verification of Active Directory and AD CS Escalation Auditors

> **Author:** Koality-Assured
> **Companion post:** Read the practitioner walkthrough on [ketron.dev/blog/ad-adcs-offline-audit-verification](https://ketron.dev/blog/ad-adcs-offline-audit-verification) or inspect the [blog source on GitHub](https://github.com/Koality-Assured/koality-blog/blob/main/posts/Security/ad-adcs-offline-audit-verification/POST.md).

## Abstract

Defensive Active Directory (AD) and Active Directory Certificate Services (AD CS) audit scripts often pass unit tests built on PowerShell custom objects while failing against real Windows `.NET` directory types, operator-precedence edge cases, and current protocol flags. Using 100% synthetic `corp.example.com` fixtures, an ephemeral OpenSSL 3.3.1 / Python 3.11.9 PKCS #10 corpus, and an offline Pester 3.4.0 harness on Windows PowerShell 5.1, we evaluated four PowerShell AD/AD CS auditors (`Koality-Assured/powershell-scripts@ced42808`), one PKCS #10 CSR validator (`Koality-Assured/PowerShell-PKI-Tools@bea944f9`), and a Python AD/GPO snapshot evaluator (`evaluate_ad_gpo_snapshot.py` paired with `_common.py`).

Although the upstream PKI Pester suite passed `11/11` assertions (`1.19 s`), adversarial verification exposed eight concrete defect sites across seven bug classes in `powershell-scripts` (including silent `0`-finding false negatives from `.SecurityIdentifier` lookups on real `.NET` `ActiveDirectoryAccessRule` objects, wrong `CT_FLAG_ENROLLEE_SUPPLIES_SUBJECT` `0x00010000` vs. `0x00000001` ESC1 flagging, wrong AD Schema enrollment/autoenrollment GUIDs, swapped DCSync replication GUIDs, and a comma-precedence bug that drops every computer account from domain-wide delegation sweeps), three AD CS template blind spots (`CT_FLAG_NO_SECURITY_EXTENSION` `0x00080000`, `msPKI-Certificate-Application-Policy` divergence, and `BUILTIN\Account Operators` `S-1-5-32-548`), two CSR policy gaps (unblocked UPN SAN spoofing via `otherName` `1.3.6.1.4.1.311.20.2.3` and an unenforced `$AllowedSignatureAlgorithms` parameter), and one unreachable `group_policy.password.*` schema path blocked by `_common.py` secret-key filtering.

We then verified fixes across all three codebases offline using the same synthetic corpus under 100% real `.NET ActiveDirectorySecurity` objects (`AUDIT_EXPECT_PATCHED=1`). All targeted regressions passed locally (`10/10` verification harness blocks in `1.72 s`, `72/72` upstream `powershell-scripts` Pester checks in `4.55 s`, `47/47` `PowerShell-PKI-Tools` Pester checks in `2.6 s`, `5/5` Python framework tests in `6.763 s`, `10/10` Python snapshot evaluator tests in `0.008 s`, and `0` `adversarial_review.py` violations across both PowerShell repos). As of `2026-12-09`, the upstream remediations remain open pull requests awaiting CI workflow cleanup and maintainer merge (`PowerShell-PKI-Tools` PR #1 at `be99efc1`; `powershell-scripts` PR #4 at `52d51f83`), and the Python evaluator fix sits on a local working branch; `main` on those repositories is not claimed to be patched.

---

## 1. Thesis, research questions, audience, and scope

**Thesis.** Passing mock-based unit tests does not establish detection accuracy for AD and AD CS escalation auditors because `.NET` ACL types (`ActiveDirectoryAccessRule`), PowerShell operator precedence, dual EKU template attributes, and post-KB5014754 certificate flags introduce silent false negatives and false positives that only protocol-pinned, type-faithful offline verification exposes.

**Research questions.**

1. Which exact protocol bitmasks, OIDs, Rights-GUIDs, and KDC enforcement rules govern AD CS ESC1-ESC4 and ESC9, Kerberos delegation (Unconstrained, Constrained/S4U, RBCD), AdminSDHolder/SDProp, DCSync, and PKCS #10 CSR validation under primary vendor specifications?
2. How do first-party PowerShell and Python defensive auditors behave when tested offline against real `.NET System.DirectoryServices` ACL objects, single-object `Set-StrictMode -Version Latest` edge cases, explicit `Deny` ACEs, and adversarial PKCS #10 CSRs?
3. What defect classes and protocol blind spots separate mock-passing baseline scripts from patched detection logic, and what deterministic checks verify remediation without a live domain controller?

**Audience.** Windows security engineers, PKI administrators, detection engineers, and defensive tooling maintainers building or auditing offline AD and AD CS posture evaluators.

**Measured execution environment.** All empirical runs executed offline on Windows 11 (`OS 10.0.26300`, CLR `4.0.30319.42000`) with Windows PowerShell `5.1.26100.10248`, Pester `3.4.0`, OpenSSL `3.3.1` (4 Jun 2024), and Python `3.11.9` (`cryptography 44.0.1`), using synthetic `corp.example.com` identities and synthetic domain SIDs (`S-1-5-21-1111111111-2222222222-3333333333-*`). No live Domain Controller, Enterprise CA, KDC, or RSAT `ActiveDirectory` installation was connected.

---

## 2. Threat taxonomy and primary-source protocol baseline

Every offline auditor assertion must map to an unambiguous specification constant rather than secondary blog summaries. Across our source verification (`supporting/SOURCES.md`), five protocol invariants proved essential to avoiding bitmask swaps and wrong-attribute assumptions.

### 2.1 Framework and weakness mapping

- **MITRE ATT&CK v19.1:** `T1649` v1.2 (Steal or Forge Authentication Certificates, mitigations `M1015`, `M1047`, `M1042`, `M1041`), `T1558` / `.001`-`.004` (Kerberos Ticket Abuse), `T1003.006` (DCSync), `T1484` / `.001` (Domain/GPO Modification), `T1098` (Account Manipulation), `T1134.005` (SID-History Injection), `T1557.001` (SMB/HTTP Relay), and `T1550.003` (Pass the Ticket).
- **CWE List 4.20:** `CWE-266`, `CWE-269`, `CWE-276`, `CWE-287`, `CWE-290`, `CWE-295` (Improper Certificate Validation), `CWE-326`, `CWE-327`, `CWE-328`, `CWE-347`, `CWE-732`, and `CWE-863`.
- **NIST CSF 2.0 & SP 800-53 Rev. 5:** `ID.RA-01`, `PR.AA-01`-`05`, `PR.DS-01`-`02`, `PR.PS-01`, `DE.CM-03`, `DE.CM-09`; `AC-2`, `AC-3`, `AC-6`, `AU-2`, `CM-2`, `IA-2`, `IA-5`, `SC-12`, `SC-13`, `SC-17`.

### 2.2 Pinned protocol constants

**Table 1: Primary-Source Protocol Constants Governing Offline Verification**

| Domain | Attribute / Artifact | Exact Bitmask, OID, or GUID | Primary Source | Critical Verification Pitfall |
| :--- | :--- | :--- | :--- | :--- |
| **AD CS Subject Flag** | `msPKI-Certificate-Name-Flag` | `0x00000001` (`CT_FLAG_ENROLLEE_SUPPLIES_SUBJECT`); `0x00010000` (`..._ALT_NAME`) | `[MS-CRTD]` 2.28; `[MS-WCCE]` 3.2.2.6.2.1.4.5.9 | CA ignores `0x00010000` on server side; `[MS-CRTD]` 2.26 has no `0x200` flag. Auditors must key ESC1 on `0x00000001`. |
| **AD CS Enrollment Flags** | `msPKI-Enrollment-Flag` | `0x00000002` (`PEND_ALL_REQUESTS`), `0x00000800` (`ALLOW_EOBO`), `0x00080000` (`CT_FLAG_NO_SECURITY_EXTENSION`) | `[MS-CRTD]` 2.26; `[MS-WCCE]` 2.2.2.7.7.4 | `0x00080000` suppresses `szOID_NTDS_CA_SECURITY_EXT` (`1.3.6.1.4.1.311.25.2`), creating ESC9 bypass conditions despite KB5014754. |
| **AD CS Auth & Agent EKUs** | `pKIExtendedKeyUsage` & `msPKI-Certificate-Application-Policy` | Client Auth `1.3.6.1.5.5.7.3.2`, Smart Card `1.3.6.1.4.1.311.20.2.2`, PKINIT `1.3.6.1.5.2.3.4`, Any Purpose `2.5.29.37.0`, Request Agent `1.3.6.1.4.1.311.20.2.1` | `[MS-CRTD]` 2.12, 2.25; SpecterOps *Certified Pre-Owned* | Schema v1 omits `msPKI-Certificate-Application-Policy`; v2+ LDAP edits can diverge across both attributes. |
| **AD CS DACL Rights** | `ntSecurityDescriptor` | Enroll `0e10c968-78fb-11d2-90d4-00c04f79dc55`; AutoEnroll `a05b8cc2-17bc-4802-a710-e7c15ab866a2` | AD Schema | Template writes (`WriteDacl`, `WriteOwner`, `GenericAll`, `WriteProperty`) enable ESC4 even when unpublished unless filtered. |
| **KB5014754 Enforcement** | KDC / Schannel Registry | `StrongCertificateBindingEnforcement` (`0`/`1`/`2`), `UseSubjectAltName` (`0x1`/`0x0`), Schannel `0x18` (vs `0x1F`) | Microsoft KB5014754 (updated 2025-09-10) | Full Enforcement (`2`) became default 2025-02-11 and compatibility fallback sunset 2025-09-09; does not block `0x00080000` or ESC4. |
| **Kerberos Delegation** | `userAccountControl` & `msDS-AllowedToActOnBehalfOfOtherIdentity` | `0x00080000` (`524288` Unconstrained), `0x00100000` (`NOT_DELEGATED`), `0x01000000` (`16777216` Protocol Transition), `0x2000` (`SERVER_TRUST_ACCOUNT`) | KB 305144; Microsoft KCD Overview | Secondary docs swap `0x80000` and `0x1000000`. RBCD performs implicit `S4U2Self` (`S-1-18-1`/`2`) without `0x01000000`. |
| **AdminSDHolder / SDProp** | `CN=AdminSDHolder,CN=System,...` | 15 default protected accounts/groups; 60-min PDCE SDProp (`60`-`7200` s `AdminSDProtectFrequency`) | Microsoft Appendix C | Removing a user from a protected group leaves `adminCount=1` and disabled inheritance stale; auditors must separate drift from stale flags. |
| **DCSync Extended Rights** | `Domain-DNS` DACL | `DS-Replication-Get-Changes` (`1131f6aa-9c07-11d1-f79f-00c04fc2dcd2`), `...-All` (`1131f6ad-...`), `...-In-Filtered-Set` (`89e95b76-...`) | AD Schema | Full DCSync requires `1131f6aa-...` and `1131f6ad-...` with `AccessControlType == Allow`. |
| **PKCS #10 CSR Hygiene** | ASN.1 `CertificationRequest` | RFC 2986 self-signature; RSA `>=2048` (TLS BR 6.1.5, 112-bit) vs `>=3072` (CSBR 6.1.5, 128-bit); SHA-256+ (`SHA-1` `<80`-bit banned); UPN `otherName` `1.3.6.1.4.1.311.20.2.3` | RFC 2986; NIST SP 800-57 Pt. 1r5 Table 2; CA/B TLS BR / CSBR | Profile-aware RSA floor needed (`2048` vs `3072`); ESC1 CSRs combine benign `CN` with privileged UPN `otherName`. |

---

## 3. Three-part offline verification architecture

To avoid modifying target repositories during baseline testing while maintaining zero live AD connectivity, we split offline verification into three independent harnesses backed by synthetic `corp.example.com` fixtures.

### 3.1 Part A: PKCS #10 CSR matrix (`PowerShell-PKI-Tools`)

1. **Upstream baseline execution:** Executed `tests/Validation.Tests.ps1` via Pester `3.4.0` against `Koality-Assured/PowerShell-PKI-Tools@bea944f9d567c9ee284cc00eba156af5a73e9461`.
2. **Deterministic CSR corpus:** `supporting/benchmark/harness/generate_csr_fixtures.py` invokes OpenSSL `3.3.1` and Python `cryptography 44.0.1` inside `tempfile.TemporaryDirectory()`, generates ephemeral keys that are discarded immediately after signing, and writes 8 synthetic `.req` fixtures alongside the 7 upstream repository `.req` fixtures (15 fixtures total). Every fixture was evaluated under Default policy and Strict policy (`-RequireSan -DisallowWildcardSan`), plus `-DisallowUpnSan` and `-AllowedSignatureAlgorithms` on PR #1 (`be99efc1`).

### 3.2 Part B: Dual-mode AD/AD CS harness (`powershell-scripts`)

Because RSAT `ActiveDirectory` is absent on non-domain workstations, `supporting/benchmark/harness/AD-Auditors.Verification.Tests.ps1` injects two minimal in-memory test doubles without altering any script under test:

1. **In-memory `ActiveDirectory` module:** `New-Module -Name ActiveDirectory` exports stub cmdlets (`Get-ADRootDSE`, `Get-ADObject`, `Get-ADGroup`, `Get-ADGroupMember`, `Get-ADUser`, `Get-ADComputer`, `Set-ADAccountControl`, `Set-ADObject`) so `Import-Module ActiveDirectory` succeeds and Pester `3.4.0` `Mock` blocks intercept all queries deterministically.
2. **In-memory `Microsoft.ActiveDirectory.Management.ADAccount` CLR stub:** Compiled via `Add-Type` solely because `Test-ADKerberosDelegation.ps1` instantiates `List[Microsoft.ActiveDirectory.Management.ADAccount]`, with hyphenated AD attributes (`msDS-AllowedToDelegateTo`, `msDS-AllowedToActOnBehalfOfOtherIdentity`) attached via `Add-Member -NotePropertyName`.
3. **Dual ACL test modes:** *Fidelity Mode* constructs genuine `.NET System.DirectoryServices.ActiveDirectorySecurity` and `ActiveDirectoryAccessRule` objects (matching Windows `AD:\` PSDrive output); *Compat-Shimmed Mode* attaches synthetic `.SecurityIdentifier.Value` properties on baseline `@ced42808` solely to reach downstream ESC1-ESC4 and AdminSDHolder logic past the `.SecurityIdentifier` defect. Setting `$env:AUDIT_EXPECT_PATCHED = '1'` disables all ACL shims and enforces 100% Fidelity Mode across all 10 Pester `It` blocks.

**Figure 1: Dual-Mode Offline Verification and Baseline Failure Cascade**

```mermaid
flowchart TD
  Harness["Offline Pester 3.4.0 Harness (corp.example.com)"] --> Stubs["In-memory AD Stub Module + ADAccount CLR Type"]
  Stubs --> Mode{"ACL Mode Selection"}
  Mode -->|"Fidelity Mode (Real .NET ActiveDirectoryAccessRule)"| BaselineAcl["Baseline: $ace.SecurityIdentifier lookup"]
  Mode -->|"Compat-Shimmed Mode (Synthetic .SecurityIdentifier)"| Downstream["Baseline: Downstream ESC1-ESC4 & AdminSDHolder checks"]
  Mode -->|"Patched PR #4 (AUDIT_EXPECT_PATCHED=1)"| PatchedAcl["Patched: .IdentityReference.Translate(SecurityIdentifier)"]
  BaselineAcl -->|"Throws under StrictMode inside try/catch"| ZeroFN["Silent 0 Findings (B1a, B15a FN)"]
  Downstream -->|"Wrong 0x00010000 flag & ...befb/...30f7 GUIDs"| FlagSwap["Misses B2 & B2b (FN); Flags B2c 0x00010000 (FP)"]
  Stubs --> Deleg["Baseline Kerberos Sweep: comma before -f"]
  Deleg -->|"Drops computer filter"| MissedComp["Misses SRV-APP01$ & SRV-RBCD01$ (B11a-B14 FN)"]
  Stubs --> DcSync["Baseline DCSync: swapped GUIDs & omits Allow filter"]
  DcSync -->|"Misclassifies 1131f6aa/89e95b76 & flags Deny ACE"| DenyFP["Swapped Risk Levels + ...-1399 Deny FP (B17-B20)"]
  PatchedAcl -->|"0x00000001, true GUIDs, zero ACL shims"| CleanTP["Catches B1a, B1b, B2, B2b, B4, B5, B8b, B11a-B14, B15a; spares B2c & Deny ACE"]
```

### 3.3 Part C: Python AD/GPO snapshot evaluator

Evaluated 4 baseline synthetic JSON fixtures (`corp-ad-gpo-compliant.json`, `corp-ad-gpo-failing.json`, `corp-ad-gpo-partial.json`, `corp-ad-gpo-invalid-secret.json`) plus 1 post-remediation schema fixture (`corp-ad-gpo-password-policy.json`) against `evaluate_ad_gpo_snapshot.py --scope corp.example.com --baseline-profile org-ad-domain-controller-v1 --dry-run --json --pretty` and its unit suite (`test_windows_security.py`).

---

## 4. Empirical findings on the audited baseline

### 4.1 Part A baseline results (`PowerShell-PKI-Tools@bea944f9`)

The upstream Pester suite (`tests/Validation.Tests.ps1`) passed `11/11` assertions (`0` failed, `0` skipped, `1.19 s`, exit `0`). Across the 15-fixture PKCS #10 matrix (30 policy runs), baseline `Validation/Test-CsrRequest.ps1` exposed two policy gaps and one test-coverage artifact:

1. **Gap A1 (UPN SAN spoofing accepted under Default and Strict):** `synth_upn_san_spoof.req` pairs a benign `CN=lowpriv-user.corp.example.com` with `SubjectAlternativeName` entries `DNS: lowpriv-user.corp.example.com` and `Other(11): administrator@corp.example.com` (Microsoft UPN `otherName` OID `1.3.6.1.4.1.311.20.2.3`). Baseline `Test-CsrRequest.ps1` extracted both SAN entries and still returned `IsValid: true` with `0` UPN warnings under both Default and Strict policies.
2. **Gap A2 (Unenforced `$AllowedSignatureAlgorithms` allowlist):** Lines 69-74 of `Validation/Test-CsrRequest.ps1@bea944f9` declared and documented `$AllowedSignatureAlgorithms`, while lines 366-371 enforced only `$ForbiddenSignatureAlgorithms`. Passing an explicit algorithm allowlist had no effect.
3. **ASN.1 decode short-circuit vs. `CheckSignature(0x1)`:** Upstream `corrupted_signature.req` fails ASN.1 decoding (`CSR format error: Unable to decode PKCS#10 Certificate Request stream.`) before reaching `CX509CertificateRequestPkcs10.CheckSignature(0x1)`. Generating `synth_tampered_sig_valid_asn1.req` (valid ASN.1 with a single flipped signature bit) confirmed that `CheckSignature(0x1)` properly rejects invalid proof-of-possession signatures (`SignatureValid: false`).
4. **Exit-code propagation caveat:** Line 459 sets `$global:LASTEXITCODE = 1` on invalid CSRs without terminating inline PowerShell calls with a non-zero host exit code unless callers inspect `IsValid` or `$LASTEXITCODE`.

**Table 2: Part A 15-CSR Policy Matrix (`bea944f9` Baseline vs. `be99efc1` PR #1)**

| Fixture | Origin | Key / SigAlg | Baseline Default / Strict | PR #1 Default / Strict (`be99efc1`) | Diagnostic Highlight |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `valid_rsa2048.req` | Repo | RSA-2048 `sha256RSA` | `True` / `True` | `True` / `True` | NIST `<3072` warning (`sha256RSA` rejected if excluded from `-AllowedSignatureAlgorithms`) |
| `valid_rsa4096.req` | Repo | RSA-4096 `sha256RSA` | `True` / `True` | `True` / `True` | `0` warnings |
| `valid_ecc384.req` | Repo | ECC P-384 `sha384ECDSA` | `True` / `True` | `True` / `True` | `0` warnings |
| `weak_rsa1024.req` | Repo | RSA-1024 `sha256RSA` | `False` / `False` | `False` / `False` | Rejected (`Insufficient RSA Key Length`) |
| `no_san.req` | Repo | RSA-2048 `sha256RSA` | `True` / `False` | `True` / `False` | Rejected under `-RequireSan` |
| `wildcard_san.req` | Repo | RSA-2048 `sha256RSA` | `True` / `False` | `True` / `False` | Rejected under `-DisallowWildcardSan` |
| `corrupted_signature.req` | Repo | Unknown / `0` | `False` / `False` | `False` / `False` | Fails ASN.1 decode prior to `CheckSignature()` |
| `synth_rsa2048_valid.req` | Synthetic | RSA-2048 `sha256RSA` | `True` / `True` | `True` / `True` | Rejected when `-AllowedSignatureAlgorithms @('sha384RSA','sha384ECDSA')` |
| `synth_rsa3072_valid.req` | Synthetic | RSA-3072 `sha256RSA` | `True` / `True` | `True` / `True` | `0` warnings |
| `synth_rsa2048_sha1.req` | Synthetic | RSA-2048 `sha1RSA` | `False` / `False` | `False` / `False` | Rejected (`Forbidden Signature Algorithm: 'sha1RSA'`) |
| `synth_upn_san_spoof.req` | Synthetic | RSA-2048 `sha256RSA` | **`True` / `True`** | `True` (warn) / **`False`** | **Gap A1:** Baseline returned `0` UPN warnings; PR #1 warns on Default & blocks on `-Strict` / `-DisallowUpnSan` |
| `synth_multi_san_wildcard.req` | Synthetic | RSA-3072 `sha256RSA` | `True` / `False` | `True` / `False` | Extracts DNS, wildcard `*.corp.example.com`, IP `192.0.2.10`, URI |
| `synth_ecc_p256_valid.req` | Synthetic | ECC P-256 `sha256ECDSA` | `True` / `True` | `True` / `True` | Rejected when `-AllowedSignatureAlgorithms @('sha384RSA','sha384ECDSA')` |
| `synth_ecc_p384_valid.req` | Synthetic | ECC P-384 `sha384ECDSA` | `True` / `True` | `True` / `True` | `0` warnings |
| `synth_tampered_sig_valid_asn1.req` | Synthetic | RSA-2048 `sha256RSA` | `False` / `False` | `False` / `False` | Valid ASN.1 reaches `CheckSignature(0x1)` and fails cleanly (`SignatureValid: false`) |

### 4.2 Part B baseline defects and blind spots (`powershell-scripts@ced42808`)

Running `AD-Auditors.Verification.Tests.ps1` against baseline `powershell-scripts@ced42808` passed `10/10` Pester assertions (`1.75 s`, exit `0`) and proved eight defect sites across seven bug classes plus three AD CS template blind spots:

1. **Defects B1 & B2 (`.SecurityIdentifier` StrictMode false negatives):** `PKI/Test-ADCSCertificateTemplates.ps1:262` (`B1a`) and `ActiveDirectory/Test-ADAdminSDHolderDrift.ps1:171` (`B15a`) reference `$ace.SecurityIdentifier` on access rules returned by `Get-Acl`. Real `.NET System.DirectoryServices.ActiveDirectoryAccessRule` objects expose `.IdentityReference` (not `.SecurityIdentifier`). Under `Set-StrictMode -Version Latest`, that lookup throws inside a `try/catch` block, causing both scripts to silently return **`0` findings** on ESC1 templates and `AdminSDHolder` ACL backdoors when executed against real `AD:\` ACL objects.
2. **Defect B3 (Scalar `.Count` StrictMode crash):** When `Get-ADObject` returns a single template object rather than an array, `PKI/Test-ADCSCertificateTemplates.ps1:225` evaluates `$templates.Count` under `Set-StrictMode -Version Latest` and crashes fatally with `The property 'Count' cannot be found on this object` (`B1b`). Single-CA environments trigger a similar warning at line `196`.
3. **Defect B4 (Wrong ESC1 subject flag `0x00010000` vs. `0x00000001`):** `PKI/Test-ADCSCertificateTemplates.ps1:90` keyed ESC1 detection on `0x00010000` (`CT_FLAG_ENROLLEE_SUPPLIES_SUBJECT_ALT_NAME`) rather than `0x00000001` (`CT_FLAG_ENROLLEE_SUPPLIES_SUBJECT`). Because `[MS-WCCE]` 3.2.2.6.2.1.4.5.9 requires the CA to ignore `0x00010000` on the server side, baseline `ced42808` both missed genuine `0x00000001` ESC1 templates (`ESC1-Classic` `B2`, `ESC1-AutoEnroll` `B2b`) and falsely flagged the negative-control `ESC1-ClientSanFlagOnly` (`0x00010000` alone, `B2c`) as `PKI-ESC-001` Critical.
4. **Defect B5 (Wrong AD Schema enrollment & autoenrollment Rights-GUIDs):** `PKI/Test-ADCSCertificateTemplates.ps1:101-102` used non-schema GUIDs (`...befb` instead of `0e10c968-78fb-11d2-90d4-00c04f79dc55` for `Certificate-Enrollment`, and `a05b8cc2-17bc-402b-a706-e1904e5230f7` instead of `a05b8cc2-17bc-4802-a710-e7c15ab866a2` for `Certificate-AutoEnrollment`), preventing matches against live AD Schema extended-right ACEs.
5. **Defect B6 (Swapped DCSync Schema GUIDs):** `ActiveDirectory/Test-DCSyncReplicationRights.ps1:97-98` swapped `DS-Replication-Get-Changes` (`1131f6aa-9c07-11d1-f79f-00c04fc2dcd2`) and `DS-Replication-Get-Changes-In-Filtered-Set` (`89e95b76-444d-4c62-991a-0facbeda640c`), misclassifying true `1131f6aa-...` (`Get-Changes`) grants on `...-1301` and `...-1302` as `Medium` (`In-Filtered-Set`) while elevating `89e95b76-...` (`...-1303`) to `High` (`Get-Changes`).
6. **Defect B7 (Comma vs. `-f` operator precedence drops every computer account):** In `ActiveDirectory/Test-ADKerberosDelegation.ps1:191-194`, the array literal `(&"...{0}" -f $UAC, &"...{0}" -f $UAC)` evaluates `,` before `-f`. PowerShell binds the second string as an unused format argument to the first `-f`, collapsing `$queryFilters` to a one-element user-only filter. Domain-wide delegation sweeps (`B11a-B14`) returned only `2` findings (`svc-web-s4u` `AD-DELEG-002` and `adm-unprotected` `AD-DELEG-003`) and **missed both `SRV-APP01$` (unconstrained) and `SRV-RBCD01$` (RBCD)**, even though targeted `-Identity` queries (`B11b-B13b`) caught both.
7. **Defect B8 (Explicit `Deny` ACE false positive in DCSync):** `ActiveDirectory/Test-DCSyncReplicationRights.ps1:210-306` inspects extended-right GUIDs on `Domain-DNS` without filtering `AccessControlType -eq 'Allow'`. In `B17-B20`, an explicit `Deny` ACE for `...-1399` was reported as a **`Critical` DCSync finding** alongside true `Allow` exposures (`...-1301`, `...-1302`, `...-1303`).
8. **Three AD CS protocol blind spots (Compat-Shimmed Mode):** Even with `.SecurityIdentifier` shimmed on `@ced42808`, `Test-ADCSCertificateTemplates.ps1` returned `0` findings on `B4` (`ESC9-NoSecurityExt` with `CT_FLAG_NO_SECURITY_EXTENSION` `0x00080000` uninspected), `B5` (`ESC1-AppPolicyOnly` using `msPKI-Certificate-Application-Policy` with `pKIExtendedKeyUsage=$null`, where `@($null).Count -eq 1` also blocked empty-EKU fallback), and `B8b` (`ESC4-AccountOps` granting `GenericAll` to `BUILTIN\Account Operators` `S-1-5-32-548`, omitted from `$LOW_PRIV_SIDS`).

**Table 3: Part B Scenario Verification Matrix (`ced42808` Baseline vs. `52d51f83` PR #4)**

| Scenario ID | Auditor | Test Condition | Baseline (`ced42808`) | Patched PR #4 (`52d51f83`, Fidelity) | Classification Delta |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `B1a` | `Test-ADCSCertificateTemplates` | Real `.NET ActiveDirectoryAccessRule` (`...dc55`) on `ESC1-Fidelity` (`0x00000001`) | `0` findings (StrictMode throw in `try/catch` + `0x00000001` missed) | `1` finding (`PKI-ESC-001`) | **FN -> TP** |
| `B1b` | `Test-ADCSCertificateTemplates` | Single CA + single template (`0x00000001`, `...dc55`) under `StrictMode` | Fatal crash (`$templates.Count` missing) | `1` finding (`PKI-ESC-001`, `Threw=False`) | **Crash -> TP** |
| `B2` | `Test-ADCSCertificateTemplates` | `ESC1-Classic` (`0x00000001` + Client Auth + Auth Users Enroll `0e10c968-78fb-11d2-90d4-00c04f79dc55`) | `0` findings (checked `0x00010000` & `...befb`, shimmed) | `1` finding (`PKI-ESC-001`, Fidelity) | **FN -> TP** |
| `B2b` | `Test-ADCSCertificateTemplates` | `ESC1-AutoEnroll` (`0x00000001` + Client Auth + Auth Users AutoEnroll `a05b8cc2-17bc-4802-a710-e7c15ab866a2`) | `0` findings (missed `0x00000001` & used `...30f7`, shimmed) | `1` finding (`PKI-ESC-001`, Fidelity) | **FN -> TP** |
| `B2c` | `Test-ADCSCertificateTemplates` | `ESC1-ClientSanFlagOnly` (`0x00010000` alone + Client Auth, negative control per `[MS-WCCE]`) | `1` finding (`PKI-ESC-001` Critical FP, shimmed) | `0` findings (`0x00010000` alone spared, Fidelity) | **FP -> TN** |
| `B3` | `Test-ADCSCertificateTemplates` | `ESC1-ManagerApproval` (`0x00000001` + `0x2` `PEND_ALL_REQUESTS`) | `0` findings (shimmed) | `0` findings (Fidelity) | **TN** |
| `B4` | `Test-ADCSCertificateTemplates` | `ESC9-NoSecurityExt` (`0x80000` + Client Auth) | `0` findings (`0x80000` uninspected) | `1` finding (`PKI-ESC-009`) | **FN -> TP** |
| `B5` | `Test-ADCSCertificateTemplates` | `ESC1-AppPolicyOnly` (`0x00000001` + `msPKI-Certificate-Application-Policy`) | `0` findings (attr ignored + `@($null).Count` + `0x00000001` missed) | `1` finding (`PKI-ESC-001`) | **FN -> TP** |
| `B6` | `Test-ADCSCertificateTemplates` | `ESC2-AnyPurpose` (`2.5.29.37.0`) & `ESC2-EmptyEku` | `2` findings (`PKI-ESC-002`, shimmed) | `2` findings (`PKI-ESC-002`, Fidelity) | **TP (Verified Fidelity)** |
| `B7` | `Test-ADCSCertificateTemplates` | `ESC3-CertAgent` (`1.3.6.1.4.1.311.20.2.1`) | `1` finding (`PKI-ESC-003`, shimmed) | `1` finding (`PKI-ESC-003`, Fidelity) | **TP (Verified Fidelity)** |
| `B8a/c` | `Test-ADCSCertificateTemplates` | `ESC4-DomainUsers` (`-513`) & `ESC4-AuthUsers` (`S-1-5-11`) | `2` findings (`PKI-ESC-004`, shimmed) | `2` findings (`PKI-ESC-004`, Fidelity) | **TP (Verified Fidelity)** |
| `B8b` | `Test-ADCSCertificateTemplates` | `ESC4-AccountOps` (`S-1-5-32-548` `GenericAll`) | `0` findings (`S-1-5-32-548` omitted) | `1` finding (`PKI-ESC-004`) | **FN -> TP** |
| `B9a/b` | `Test-ADCSCertificateTemplates` | `ESC4-Unpublished` (`PublishedOnly` `$true` vs `$false`) | `0` (`$true`) / `1` (`$false`, shimmed) | `0` (`$true`) / `1` (`$false`, Fidelity) | **Expected / Design** |
| `B10` | `Test-ADCSCertificateTemplates` | `Hardened-Workstation` (control) | `0` findings | `0` findings | **TN** |
| `B11a-B14` | `Test-ADKerberosDelegation` | Domain sweep (`SRV-APP01$`, `DC01$`, `svc-web-s4u`, `SRV-RBCD01$`, `adm-unprotected`) | `2` findings (`svc-web-s4u`, `adm-unprotected`; `0` computers) | `4` findings (adds `SRV-APP01$` `AD-DELEG-001`, `SRV-RBCD01$` `AD-DELEG-004`; `DC01$` spared) | **FN -> TP** |
| `B11b-B13b` | `Test-ADKerberosDelegation` | `-Identity` queries (`SRV-APP01$`, `DC01$`, `SRV-RBCD01$`) | `2` findings (`DC01$` spared) | `2` findings (`DC01$` spared) | **TP / TN** |
| `B15a` | `Test-ADAdminSDHolderDrift` | Real `.NET ActiveDirectoryAccessRule` on `AdminSDHolder` | `0` findings (StrictMode throw) | `1` finding (`AD-SDPROP-001`) | **FN -> TP** |
| `B15b-B16` | `Test-ADAdminSDHolderDrift` | Anomalous `WriteDacl` + `jdoe-orphan` + active/nested admins | `2` findings (shimmed ACL only) | `2` findings (`AD-SDPROP-001`, `AD-SDPROP-002`, real `.NET` ACL) | **Verified Fidelity** |
| `B17-B20` | `Test-DCSyncReplicationRights` | Non-DC `...-1301` (`1131f6aa` + `1131f6ad`), `...-1302` (`1131f6aa`), `...-1303` (`89e95b76`), defaults, explicit `Deny` `...-1399` | `5` findings (`...-1399` `Deny` ACE as `Critical` FP; `1131f6aa` misclassified as `In-Filtered-Set(Medium)`; `89e95b76` misclassified as `Get-Changes(High)`) | `4` findings (`...-1301` `Critical` + `High`, `...-1302` `High`, `...-1303` `In-Filtered-Set(Medium)`; `...-1399` `0` FP) | **GUID Swap + FP -> TN** |
| `B19b` | `Test-DCSyncReplicationRights` | `-ExcludeDefaultPrincipals $false` (`-516`) | `1` Low finding | `1` Low finding | **TP** |

### 4.3 Part C baseline results and schema collision

Baseline `evaluate_ad_gpo_snapshot.py` correctly classified the four initial synthetic snapshots, yet revealed a collision with `_common.py`'s `reject_credential_keys()` safety filter:

**Table 4: Part C Snapshot Matrix and Schema Collision (`evaluate_ad_gpo_snapshot.py`)**

| Fixture | Exit Code | `ok` | `status` | Passed / Failed / Unknown | Observed Behavior |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `corp-ad-gpo-compliant.json` | `0` | `true` | `compliant` | `12 / 0 / 0` | All 12 baseline AD/GPO controls verified. |
| `corp-ad-gpo-failing.json` | `1` | `false` | `non_compliant` | `4 / 8 / 0` | Flags weak `password_min_length` (`8 < 14`), `password_history_count` (`12 < 24`), `account_lockout_threshold` (`0`), `recycle_bin_enabled` (`false`), `windows_laps_enabled` (`false`), `ldap_signing` (`optional`), `ldap_channel_binding` (`never`), `ntlm_restriction` (`disabled`). |
| `corp-ad-gpo-partial.json` | `1` | `false` | `insufficient_evidence` | `4 / 0 / 8` | Preserves 8 missing controls as `unknown` without guessing. |
| `corp-ad-gpo-invalid-secret.json` | `2` | `false` | `null` | `null` | Rejects forbidden key prior to evaluation (`credential field fixture.metadata.secret is not accepted`). |
| `<stdin:group_policy.password>` (Baseline collision) | `2` | `false` | `null` | `null` | `_common.py` `_FORBIDDEN_KEYS` contains `"password"`, making baseline candidate path `group_policy.password.*` unreachable. |
| `corp-ad-gpo-password-policy.json` (Patched evaluator) | `0` | `true` | `compliant` | `12 / 0 / 0` | Resolves `group_policy.password_policy.min_length` / `history_count` cleanly while still rejecting `"password"` keys with exit `2`. |

---

## 5. Remediation engineering and before/after verification delta

Following baseline discovery, scoped patches were developed across all three repositories and re-verified offline against the identical `corp.example.com` fixtures and synthetic SIDs. None of the upstream remediations have merged to `main` as of `2026-12-09`; their exact branch, test, and CI states are recorded below.

### 5.1 Applied fixes and hardening invariants

1. **`PowerShell-PKI-Tools` PR #1 (`be99efc1`, open awaiting merge/CI):**
   - Added UPN `otherName` (`1.3.6.1.4.1.311.20.2.3`) detection in `Validation/Test-CsrRequest.ps1`: emits an explicit ESC1 warning when a CSR pairs a different `CN` with a UPN SAN under Default policy, and rejects UPN SANs (`IsValid: false`) under `-DisallowUpnSan` or `-Strict`.
   - Enforced `$AllowedSignatureAlgorithms` alongside `$ForbiddenSignatureAlgorithms` so restricted allowlists reject unlisted algorithms cleanly.
2. **`powershell-scripts` PR #4 (`52d51f83`, open awaiting merge/CI):**
   - Replaced `$ace.SecurityIdentifier` with `.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier])` (handling unresolvable references cleanly) in `Test-ADCSCertificateTemplates.ps1` and `Test-ADAdminSDHolderDrift.ps1`.
   - Wrapped `$templates` and CA collections with `@(...)` before reading `.Count` under `Set-StrictMode -Version Latest`.
   - Corrected the ESC1 subject flag bitmask from `0x00010000` to `0x00000001` (`CT_FLAG_ENROLLEE_SUPPLIES_SUBJECT`) and corrected the AD Schema extended-right GUIDs (`0e10c968-78fb-11d2-90d4-00c04f79dc55` for `Certificate-Enrollment`, `a05b8cc2-17bc-4802-a710-e7c15ab866a2` for `Certificate-AutoEnrollment`).
   - Added `CT_FLAG_NO_SECURITY_EXTENSION` (`0x00080000` -> `PKI-ESC-009`), unioned `pKIExtendedKeyUsage` with `msPKI-Certificate-Application-Policy` (eliminating `@($null).Count` false negatives), and added `BUILTIN\Account Operators` (`S-1-5-32-548`) to `$LOW_PRIV_SIDS`.
   - Grouped formatted filter strings `@( ("..." -f $UAC_ACCOUNTDISABLE), ("..." -f $UAC_ACCOUNTDISABLE) )` in `Test-ADKerberosDelegation.ps1` so both user and computer LDAP filters execute during domain sweeps.
   - Corrected the swapped DCSync Schema GUIDs (`1131f6aa-9c07-11d1-f79f-00c04fc2dcd2` -> `Get-Changes` `High`; `89e95b76-444d-4c62-991a-0facbeda640c` -> `In-Filtered-Set` `Medium`) and filtered ACE inspection on `AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Allow` in `Test-DCSyncReplicationRights.ps1`.
3. **Python AD/GPO evaluator (`evaluate_ad_gpo_snapshot.py`, local working branch):**
   - Updated candidate path resolution from `group_policy.password.*` to `group_policy.password_policy.*` (`min_length`, `history_count`) while keeping `"password"` in `_common.py`'s `_FORBIDDEN_KEYS` so literal credential fields continue returning exit `2`.

### 5.2 Post-remediation measurements and open PR status

**Table 5: Consolidated Before/After Verification Delta and Remediation Status (`2026-12-09`)**

| Target / Suite | Baseline (`bea944f9` / `ced42808` / Pre-Fix) | Post-Remediation Measurement | Upstream / Branch Status (`2026-12-09`) |
| :--- | :--- | :--- | :--- |
| **`PowerShell-PKI-Tools` PR #1 (`be99efc1`)** | Upstream Pester `11/11` (`1.19 s`); `synth_upn_san_spoof.req` passed Strict (`0` UPN warnings); `$AllowedSignatureAlgorithms` unenforced | Upstream Pester **`47/47`** locally (`2.6 s`), Python `5/5` (`6.763 s`), `adversarial_review.py` `0` violations (`17.20 s`); `synth_upn_san_spoof.req` warns under Default and fails under `-Strict` / `-DisallowUpnSan`; `-AllowedSignatureAlgorithms @('sha384RSA','sha384ECDSA')` rejects `sha256RSA` / `sha256ECDSA` | **Open PR #1** (`https://github.com/Koality-Assured/PowerShell-PKI-Tools/pull/1`). GH Actions failed pre-existing `setup-python@v5` `cache: 'pip'` step (no `requirements.txt` / `pyproject.toml`). |
| **`powershell-scripts` PR #4 (`52d51f83`)** | `10/10` verification blocks (`1.75 s`, shimmed for `B2`-`B10`/`B15b`): `B1a`/`B15a` `0` findings; `B1b` crashed; `B2`/`B2b` missed & `B2c` (`0x00010000`) FP; `B4`/`B5`/`B8b` `0` findings; `B11a-B14` `2` findings (`0` computers); `B17-B20` `5` findings (swapped GUIDs + `...-1399` `Deny` FP) | Upstream Pester **`72/72`** locally (`4.55 s`), `adversarial_review.py` `0` violations (`31.59 s` across 33 files); Fidelity Mode (`AUDIT_EXPECT_PATCHED=1`, zero ACL shims) passed **`10/10`** (`1.72 s`): `B1a`/`B1b`/`B15a` catch ESC1/AdminSDHolder; `B2-B10` rose from `6` to `10` findings (`0x00010000` `B2c` spared); `B11a-B14` rose from `2` to `4` findings (`SRV-APP01$`, `SRV-RBCD01$`); `B17-B20` dropped from `5` to `4` (true GUID severity + `0` `Deny` FP) | **Open PR #4** (`https://github.com/Koality-Assured/powershell-scripts/pull/4`). GH Actions Stages 1-4 + Python passed; Stage 5 hit pre-existing Pester 5 `Should Be` syntax incompatibility on `windows-latest`. |
| **`evaluate_ad_gpo_snapshot.py` (Local Branch)** | `group_policy.password.*` unreachable (`exit 2`); `4` baseline fixtures verified | `corp-ad-gpo-password-policy.json` -> exit `0` (`compliant`, `12/0/0`); `<stdin:group_policy.password>` -> exit `2`; `python -m unittest scripts/tests/test_windows_security.py -v` -> **`10/10`** (`0.008 s`) | Verified locally on isolated task branch; awaiting merge. |

---

## 6. Threats to validity, limitations, and unmeasured boundaries

1. **No live Active Directory, CA, KDC, or RSAT cmdlets:** Offline stubs replace `Get-ADObject`, `Get-ADUser`, `Get-ADComputer`, `Get-ADGroup`, and `Get-Acl`. Although Fidelity Mode uses real `.NET ActiveDirectorySecurity` and `CommonSecurityDescriptor` instances, subtle schema variations returned by live RSAT cmdlets in production forests are unmeasured.
2. **Unmeasured scripts and escalation classes:** `PKI/Test-ADCSAuthorityPosture.ps1` (CA configuration and EditF flags), ESC5-ESC7 abuse chains, live HTTP/EPA probing for ESC8, and live KDC/CA enrollment behavior remain unmeasured.
3. **PowerShell host version:** All PowerShell checks executed on Windows PowerShell `5.1.26100.10248` with Pester `3.4.0`. Cross-platform PowerShell `7+` compatibility (and Pester 5 `Should -Be` syntax migration in upstream `powershell-scripts` CI) was not executed in this verification suite.
4. **Unlisted CSR signature algorithms:** While PR #1's `-AllowedSignatureAlgorithms` enforcement was verified against `sha256RSA` and `sha256ECDSA` rejections, unlisted algorithms such as RSA-PSS or Ed25519 were not included as `.req` fixtures in the 15-CSR corpus.
5. **Pre-merge upstream state:** Because `PowerShell-PKI-Tools` PR #1 and `powershell-scripts` PR #4 remain open pending CI workflow adjustments and maintainer merge, users cloning `main` prior to merge still encounter the audited baseline commits (`bea944f9`, `ced42808`).

---

## 7. Reproducibility, evidence map, and conclusions

Every measurement, fixture, and log is archived in this paper's supporting bundle:

- **Claim-to-evidence ledger:** [`supporting/CLAIM-TO-EVIDENCE.md`](./supporting/CLAIM-TO-EVIDENCE.md) (`CLM-P01` through `CLM-U03`).
- **Primary-source access log:** [`supporting/SOURCES.md`](./supporting/SOURCES.md) (`SRC-01`-`SRC-17`, `PUB-01`-`PUB-05`).
- **Step-by-step reproduction guide:** [`supporting/REPRODUCIBILITY.md`](./supporting/REPRODUCIBILITY.md).
- **Public boundary and sanitization record:** [`supporting/PUBLIC-BOUNDARY.md`](./supporting/PUBLIC-BOUNDARY.md).
- **Self-contained harness, fixtures, and SHA-256 manifest:** [`supporting/benchmark/METHOD.md`](./supporting/benchmark/METHOD.md) and [`supporting/benchmark/`](./supporting/benchmark/) (`43` files verified via `verify_sha256_manifest.py`).

**Conclusions.**

1. **Mock-friendly Pester objects hide `.NET` CLR failures.** Replacing real `System.DirectoryServices.ActiveDirectoryAccessRule` objects with `PSCustomObject` hashes masked `$ace.SecurityIdentifier` exceptions inside `try/catch` blocks across two auditors (`B1a`, `B15a`), turning critical ACL findings into silent `0`-finding audits even while baseline tests reported green.
2. **Protocol-constant inversions and PowerShell language traps create quiet blind spots.** Keying ESC1 on `0x00010000` instead of `0x00000001` (`B2`, `B2b`, `B2c`), using wrong AD Schema enrollment/autoenrollment GUIDs (`...befb`, `...30f7`), and swapping DCSync Schema GUIDs (`1131f6aa` vs. `89e95b76`) caused simultaneous false negatives, false positives, and severity inversions; unparenthesized `,` vs. `-f` precedence dropped every computer account from domain-wide delegation sweeps (`B11a-B14`), scalar `.Count` crashed single-template runs (`B1b`), missing `AccessControlType -eq 'Allow'` flagged explicit `Deny` ACEs as critical DCSync exposures (`B17-B20`), and checking only `pKIExtendedKeyUsage` missed v2+ Application Policy templates (`B5`).
3. **Type-faithful offline suites verify fixes before touching a live domain.** Parameterizing `AD-Auditors.Verification.Tests.ps1` with real `.NET` ACL objects (`AUDIT_EXPECT_PATCHED=1`), true `[MS-CRTD]` / `[MS-WCCE]` / AD Schema constants, synthetic `otherName` UPN CSRs, and reserved-key negative snapshots exposed all fourteen issues across three repositories and verified every remediation locally with zero domain connectivity.
