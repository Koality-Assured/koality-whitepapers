# Public Boundary Record

- **Package:** Deterministic Offline Verification of Active Directory and AD CS Escalation Auditors
- **Publication date:** 2026-12-09
- **Author:** Koality-Assured
- **Decision:** Sanitized for public review; branches prepared in isolated worktrees pending independent adversarial review and final owner release approval.

This record documents every public/private boundary, sanitization rule, and upstream remediation disclosure decision for [`../PAPER.md`](../PAPER.md), the companion blog post, and [`supporting/benchmark/`](./benchmark/).

## 1. Generalization & Sanitization Rules

| Category | Public Treatment | Verification |
| :--- | :--- | :--- |
| Workstation paths, usernames, and hostnames | Stripped `user`, `machine-name`, `user-domain`, and `cwd` attributes from NUnit XML logs (`part-b-pester.xml`, `part-b-patched-pester.xml`); normalized JSON `"Source"` fields in `part-a-csr-results.json`, `part-a-csr-results-patched.json`, and `part-a-csr-allowlist-rejected.json` to repository-relative (`PowerShell-PKI-Tools/tests/fixtures/...`) and bundle-relative (`fixtures/csr/...`) paths; replaced checkout roots in PR test logs with `<ext-repo-pr1>` / `<ext-repo-pr4>`; parameterized `$env:POWERSHELL_SCRIPTS_ROOT` in `AD-Auditors.Verification.Tests.ps1`. | Automated scan confirms zero occurrences of local user profiles, hostnames, or local drive paths. |
| Active Directory identities and domains | Uses 100% synthetic `corp.example.com` DNs, synthetic hostnames (`SRV-APP01$`, `SRV-RBCD01$`, `DC01$`), RFC 5737 test IP `192.0.2.10`, synthetic domain SID prefix `S-1-5-21-1111111111-2222222222-3333333333-*`, and standard Windows well-known SIDs (`S-1-5-9`, `S-1-5-11`, `S-1-5-18`, `S-1-5-32-548`). | No real domain names, tenant GUIDs, or production SIDs appear anywhere. |
| Cryptographic keys and CSRs | `generate_csr_fixtures.py` creates keys strictly inside `tempfile.TemporaryDirectory()` and discards them immediately after signing; only public `.req` PKCS #10 requests are committed. | Zero private keys or `.pfx`/`.key` files exist in `supporting/benchmark/`. |
| Credential-key negative test fixture | `corp-ad-gpo-invalid-secret.json` contains `"secret": "SYNTHETIC_FORBIDDEN_KEY_TEST"` solely to trigger `_common.py`'s key rejection gate (`exit 2`). | Clearly synthetic sentinel string; zero real tokens or credentials. |
| Internal Python evaluator context | Part C (`evaluate_ad_gpo_snapshot.py` paired with `_common.py`) is described functionally without publishing internal workspace paths or unverified private repository URLs. | Matches `Koality-Assured` generalization policy. |

## 2. Public Artifact Boundary Table

| Artifact | Public Status | Sanitization / Boundary Note |
| :--- | :--- | :--- |
| `PAPER.md` & companion `POST.md` | Public | Reports exact baseline SHAs (`ced42808`, `bea944f9`), open remediation PR states (PR #1 `@be99efc1`, PR #4 `@52d51f83`), and explicit unmeasured scope. |
| `CLAIM-TO-EVIDENCE.md`, `SOURCES.md`, `REPRODUCIBILITY.md`, `PUBLIC-BOUNDARY.md` | Public | All claims labeled (`measured`, `primary-source fact`, `in-repo research`, `unresolved`); external URLs pinned to `2026-12-09`. |
| `supporting/benchmark/harness/*` | Public | Parameterized Pester 3.4.0 harness and ephemeral-key Python CSR generator. |
| `supporting/benchmark/fixtures/*` | Public | 8 synthetic `.req` CSRs and 5 synthetic JSON AD/GPO snapshots (`corp.example.com`). |
| `supporting/benchmark/logs/*` | Public | Sanitized UTF-8 transcripts, NUnit XML, telemetry JSON, CSR JSON, PR validation/adversarial logs, and Python evaluator JSON summaries. |

## 3. Upstream Remediation Disclosure State

All public repositories audited (`Koality-Assured/powershell-scripts`, `Koality-Assured/PowerShell-PKI-Tools`) are first-party `Koality-Assured` public repositories. Because remediation PR #1 (`PowerShell-PKI-Tools`, commit `be99efc1`) and PR #4 (`powershell-scripts`, commit `52d51f83`) are currently **open and awaiting upstream CI/merge** (and the `evaluate_ad_gpo_snapshot.py` fix sits on a local working branch), both `PAPER.md` and `POST.md` explicitly distinguish the **audited baseline commits on `main`** (`ced42808`, `bea944f9`) from the **locally verified open remediation PRs**, and never claim that either PR has merged to `main`.
