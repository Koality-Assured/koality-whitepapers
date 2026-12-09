# Evidence Traceability Matrix

This document maps all headline empirical claims and quantitative measurements reported in whitepapers in this repository to their local source metric files.

## Benchmark Isolation Architecture

In `koality-whitepapers`, benchmark evaluations and integrity manifests are intentionally self-contained within each paper's `supporting/benchmark/` directory. Each study maintains its own pinned dependencies, synthetic fixtures, hash manifests, and raw trial metrics to ensure independent reproducibility and immutability without external dependencies on other repositories (such as `ai-research-and-benchmarks`).

---

## 1. Clean-Slate Specialist Context

**Paper:** [`papers/AI-Engineering/clean-slate-specialist-context/PAPER.md`](papers/AI-Engineering/clean-slate-specialist-context/PAPER.md)  
**Primary Source:** [`papers/AI-Engineering/clean-slate-specialist-context/supporting/benchmark/metrics/summary.json`](papers/AI-Engineering/clean-slate-specialist-context/supporting/benchmark/metrics/summary.json)  
**Trial Log:** [`papers/AI-Engineering/clean-slate-specialist-context/supporting/benchmark/metrics/trial-metrics.json`](papers/AI-Engineering/clean-slate-specialist-context/supporting/benchmark/metrics/trial-metrics.json)

| Headline Metric / Claim | Paper Value | Source JSON Field | Source Value | Status |
| :--- | :--- | :--- | :--- | :--- |
| Cumulative token reduction vs. 60k baseline | 99.7220% | `key_findings.token_reduction_vs_fork_60k_pct` | 99.722 | Verified |
| Clean-slate mean cumulative input tokens | 655.33 | `by_condition.clean_slate.mean_cumulative_input_tokens` | 655.33 | Verified |
| Inherited 60k baseline mean input tokens | 235,765.73 | `by_condition.fork_60k.mean_cumulative_input_tokens` | 235765.73 | Verified |
| Clean-slate oracle pass rate | 100.0% (15/15) | `by_condition.clean_slate.oracle_pass_rate_pct` | 100.0 | Verified |
| Clean-slate distractor collision rate | 0.0% (0/15) | `by_condition.clean_slate.distractor_collision_rate_pct` | 0.0 | Verified |
| Fork 60k distractor collision rate | 46.67% (7/15) | `by_condition.fork_60k.distractor_collision_rate_pct` | 46.67 | Verified |
| Fork 60k oracle pass rate | 53.33% (8/15) | `by_condition.fork_60k.oracle_pass_rate_pct` | 53.33 | Verified |
| Total trials evaluated | 75 | `total_trials` | 75 | Verified |
| Task variants evaluated | 15 | `task_variants` | 15 | Verified |

---

## 2. Context Efficiency in Agent Harnesses

**Paper:** [`papers/AI-Engineering/context-efficiency-methods/PAPER.md`](papers/AI-Engineering/context-efficiency-methods/PAPER.md)  
**Component A Source (Headroom):** [`papers/AI-Engineering/context-efficiency-methods/supporting/benchmark/metrics/summary.json`](papers/AI-Engineering/context-efficiency-methods/supporting/benchmark/metrics/summary.json)  
**Components B–E Source (Tooling Suite):** [`papers/AI-Engineering/context-efficiency-methods/supporting/benchmark/metrics/tooling-suite-results.json`](papers/AI-Engineering/context-efficiency-methods/supporting/benchmark/metrics/tooling-suite-results.json)

| Headline Metric / Claim | Paper Value | Source JSON File | Source JSON Field | Source Value | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Headroom mean token reduction | 86.53% | `summary.json` | `overall.mean_headroom_tokens_saved_pct` | 86.53 | Verified |
| Headroom marker survival | 25/25 (100.0%) | `summary.json` | `overall.gold_markers_found` / `gold_markers_total` | 25 / 25 | Verified |
| Build log output token reduction | 97.52% | `summary.json` | `categories.build_log_output.mean_headroom_tokens_saved_pct` | 97.5222 | Verified |
| Grep hit output token reduction | 97.16% | `summary.json` | `categories.grep_hit_output.mean_headroom_tokens_saved_pct` | 97.1585 | Verified |
| JSON tool output token reduction | 64.91% | `summary.json` | `categories.json_tool_output.mean_headroom_tokens_saved_pct` | 64.9091 | Verified |
| QMD lexical top-1 accuracy | 4/4 | `tooling-suite-results.json` | `qmd.top_1_correct` | "4/4" | Verified |
| QMD mean source byte reduction | 80.97% | `tooling-suite-results.json` | `qmd.mean_selected_source_reduction_percent` | 80.9652 | Verified |
| QMD full fixture corpus size | 746 bytes | `tooling-suite-results.json` | `qmd.queries[0].full_fixture_corpus_bytes` | 746 | Verified |
| ast-grep selected function size | 282 bytes | `tooling-suite-results.json` | `ast_grep.result.selected_bytes` | 282 | Verified |
| ast-grep fixture file size | 758 bytes | `tooling-suite-results.json` | `ast_grep.result.source_bytes` | 758 | Verified |
| ast-grep byte reduction | 62.80% | `tooling-suite-results.json` | `ast_grep.result.byte_reduction_percent` | 62.7968 | Verified |
| ast-grep marker retention | 3/3 | `tooling-suite-results.json` | `ast_grep.result.gold_markers_retained` | "3/3" | Verified |
| Trafilatura mean byte reduction | 85.86% | `tooling-suite-results.json` | `webfetch.mean_byte_reduction_percent` | 85.8605 | Verified |
| Trafilatura marker retention | 15/15 | `tooling-suite-results.json` | `webfetch.gold_markers_retained` | "15/15" | Verified |
| Static prompt shared prefix | 216 bytes | `tooling-suite-results.json` | `prompt_prefix.result.declared_static_prefix_bytes` | 216 | Verified |

---

## 3. Encrypted Reveal Envelopes and Local Secret Use

- **Paper:** [`papers/AI-Engineering/zero-plaintext-vault-reveal/PAPER.md`](papers/AI-Engineering/zero-plaintext-vault-reveal/PAPER.md)
- **Primary source:** [`papers/AI-Engineering/zero-plaintext-vault-reveal/supporting/benchmark/metrics/summary.json`](papers/AI-Engineering/zero-plaintext-vault-reveal/supporting/benchmark/metrics/summary.json)
- **Trial log:** [`papers/AI-Engineering/zero-plaintext-vault-reveal/supporting/benchmark/metrics/trial-metrics.json`](papers/AI-Engineering/zero-plaintext-vault-reveal/supporting/benchmark/metrics/trial-metrics.json)

| Headline Metric / Claim | Paper Value | Source JSON Field | Source Value | Status |
| :--- | :--- | :--- | :--- | :--- |
| Synthetic fixtures evaluated | 5 | `total_fixtures_evaluated` | 5 | Verified |
| Constructed response, tool-result, replacement, and prompt-history checks | 5/5 each | `boundary_pass_rates` | 5/5 each | Verified; modeled checks only |
| Literal sentinel appearances in authored histories | 8 naive / 0 sandbox-shaped | `sentinel_leakage_counts.*literal_sentinel_appearances` | 8 / 0 | Verified |
| Raw credential appearances in authored histories | 10 naive / 0 sandbox-shaped | `sentinel_leakage_counts.*raw_credential_appearances` | 10 / 0 | Verified |
| Mean cumulative input tokens | 326.6 naive / 193.8 sandbox-shaped | `token_consumption_comparison.mean_*_cumulative_input_tokens` | 326.6 / 193.8 | Verified |
| Token reduction | 35.26% unweighted mean by fixture; 40.66% between displayed means | `token_consumption_comparison.*reduction_percentage` | 35.26% / 40.66% | Verified; distinct aggregations |
| Python string-replacement input | 50 KiB synthetic UTF-8 | `cryptographic_microbenchmarks[python_string_replacement_50kib_log].details` | exactly 50 KiB | Verified; not MCP scrubber timing |

The Python runner uses a prewarmed tokenizer cache and rejects cache-miss downloads. These values describe constructed Python data; they are not runtime containment results.


---

## 4. Empirical Retrieval Cost Layers

- **Paper:** [`papers/AI-Engineering/empirical-retrieval-cost-layers/PAPER.md`](papers/AI-Engineering/empirical-retrieval-cost-layers/PAPER.md)
- **Primary source:** [`papers/AI-Engineering/empirical-retrieval-cost-layers/supporting/benchmark/metrics/summary.json`](papers/AI-Engineering/empirical-retrieval-cost-layers/supporting/benchmark/metrics/summary.json)
- **Trial log:** [`papers/AI-Engineering/empirical-retrieval-cost-layers/supporting/benchmark/metrics/trial-metrics.json`](papers/AI-Engineering/empirical-retrieval-cost-layers/supporting/benchmark/metrics/trial-metrics.json)

| Headline Metric / Claim | Paper Value | Source JSON Field | Source Value | Status |
| :--- | :--- | :--- | :--- | :--- |
| Single-turn token reduction vs. grep | 60.40% | `summary.mean_token_savings_pct` | 60.4 | Verified |
| Arm A single-turn input tokens | 29,662 | `summary.single_turn_arm_a_tokens` | 29662 | Verified |
| Arm B single-turn input tokens | 11,746 | `summary.single_turn_arm_b_tokens` | 11746 | Verified |
| Cumulative 10-turn tokens saved | 179,160 | `summary.net_cumulative_tokens_saved` | 179160 | Verified |
| Claude 3.5 Sonnet cost reduction | 92.48% | `pricing.claude-3-5-sonnet.net_savings_pct` | 92.48 | Verified |
| Gemini 3.8 Flash cost reduction | 87.15% | `pricing.gemini-3-8-flash.net_savings_pct` | 87.15 | Verified |
| Total scenarios evaluated | 5 | `trials.length` | 5 | Verified |

---

## 5. Commit-Bound Proof Gates and Blind Adversarial Review

- **Paper:** [`papers/AI-Engineering/commit-bound-proof-gates/PAPER.md`](papers/AI-Engineering/commit-bound-proof-gates/PAPER.md)
- **Primary source:** [`papers/AI-Engineering/commit-bound-proof-gates/supporting/benchmark/metrics/summary.json`](papers/AI-Engineering/commit-bound-proof-gates/supporting/benchmark/metrics/summary.json)
- **Routing source:** [`papers/AI-Engineering/commit-bound-proof-gates/supporting/benchmark/metrics/routing-metrics.json`](papers/AI-Engineering/commit-bound-proof-gates/supporting/benchmark/metrics/routing-metrics.json)
- **Blind-trial source:** [`papers/AI-Engineering/commit-bound-proof-gates/supporting/benchmark/metrics/blind-trial-results.json`](papers/AI-Engineering/commit-bound-proof-gates/supporting/benchmark/metrics/blind-trial-results.json)

| Headline Metric / Claim | Paper Value | Source JSON File | Source JSON Field | Source Value | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Proof-gate scenarios evaluated | 31 (10 runs = 310/arm) | `summary.json` | `proof_gate_benchmark.total_scenarios` | 31 | Verified |
| Strict commit-bound accuracy / fail-closed | 100.00% / 100.00% | `summary.json` | `proof_gate_benchmark.arms.strict_commit_bound.overall_accuracy_pct` / `fail_closed_rate_pct` | 100.0 / 100.0 | Verified |
| Ancestry-only accuracy / false-accept | 74.19% / 28.57% | `summary.json` | `proof_gate_benchmark.arms.ancestry_only.overall_accuracy_pct` / `false_accept_rate_pct` | 74.19 / 28.57 | Verified |
| Naive status-only accuracy / false-accept | 29.03% / 78.57% | `summary.json` | `proof_gate_benchmark.arms.naive_status_only.overall_accuracy_pct` / `false_accept_rate_pct` | 29.03 / 78.57 | Verified |
| Strict gate median latency (p50 / p95) | 104.0581 ms / 115.5478 ms | `summary.json` | `proof_gate_benchmark.arms.strict_commit_bound.latency.p50_ms` / `p95_ms` | 104.0581 / 115.5478 | Verified |
| Negative-routing classifier accuracy | 100.00% (16/16) | `routing-metrics.json` | `classifiers.deterministic_boundary.accuracy_pct` | 100.0 | Verified |
| Naive file-count under-escalation rate | 62.50% (5/8) | `routing-metrics.json` | `classifiers.naive_file_count.under_escalation_rate_pct` | 62.5 | Verified |
| Clean-slate blind vs non-blind block verdicts | 4/4 vs 4/4 (0.0% delta) | `blind-trial-results.json` | `summary.arm_b_blind.block_verdicts` / `binary_block_verdict_delta_pct` | 4 / 0.0 | Verified |
| Blind vs non-blind total findings | 15 vs 14 | `blind-trial-results.json` | `summary.arm_b_blind.total_findings` / `arm_a_non_blind.total_findings` | 15 / 14 | Verified |

---

## 6. STRIDE Threat Modeling for Autonomous Coding Agents

**Paper:** [`papers/AI-Engineering/stride-autonomous-coding-agents/PAPER.md`](papers/AI-Engineering/stride-autonomous-coding-agents/PAPER.md)

**Claim ledger:** [`supporting/CLAIM-TO-EVIDENCE.md`](papers/AI-Engineering/stride-autonomous-coding-agents/supporting/CLAIM-TO-EVIDENCE.md)

**Source log:** [`supporting/SOURCES.md`](papers/AI-Engineering/stride-autonomous-coding-agents/supporting/SOURCES.md)

**Reproducibility:** [`supporting/REPRODUCIBILITY.md`](papers/AI-Engineering/stride-autonomous-coding-agents/supporting/REPRODUCIBILITY.md)

**Boundary record:** [`supporting/PUBLIC-BOUNDARY.md`](papers/AI-Engineering/stride-autonomous-coding-agents/supporting/PUBLIC-BOUNDARY.md)

| Evidence family | Paper location | Supporting evidence | Status |
| :--- | :--- | :--- | :--- |
| Framework and catalog identifiers | §§3–4 | Claim ledger CLM-01–CLM-05; source log SRC-01–SRC-10 | Verified against the dated primary-source catalog snapshots |
| Trust boundaries and threat matrix | §§2–3 | Claim ledger CLM-08 and CLM-18 | Generalized analytical model |
| Worktree, path, and delegation controls | §§5–6.1 | Claim ledger CLM-06–CLM-09 | Measured controls with disclosed cooperative limits |
| Web distillation and sanitizer limits | §6.2 and §8 | Claim ledger CLM-10–CLM-13 | Measured synthetic fixtures; live model compliance unresolved |
| Loopback SSRF and truncation | §6.3 | Claim ledger CLM-14–CLM-15 | Measured synthetic probes |
| Public redaction and structural gates | §6.4 | Claim ledger CLM-16–CLM-17 | Measured validation controls |
| Unmeasured boundaries | §8; companion post §6 | Claim ledger CLM-20–CLM-21 | Explicitly unresolved and excluded from quantitative conclusions |

---

## 7. Deterministic Offline Verification of Active Directory and AD CS Escalation Auditors

**Paper:** [`papers/Security/ad-adcs-offline-audit-verification/PAPER.md`](papers/Security/ad-adcs-offline-audit-verification/PAPER.md)  
**Part A CSR Results (Baseline / Patched):** [`part-a-csr-results.json`](papers/Security/ad-adcs-offline-audit-verification/supporting/benchmark/logs/part-a-csr-results.json) / [`part-a-csr-results-patched.json`](papers/Security/ad-adcs-offline-audit-verification/supporting/benchmark/logs/part-a-csr-results-patched.json)  
**Part B Telemetry (Baseline / Patched):** [`part-b-telemetry.json`](papers/Security/ad-adcs-offline-audit-verification/supporting/benchmark/logs/part-b-telemetry.json) / [`part-b-patched-telemetry.json`](papers/Security/ad-adcs-offline-audit-verification/supporting/benchmark/logs/part-b-patched-telemetry.json)  
**Part C Summary (Baseline / Patched):** [`part-c-summary.json`](papers/Security/ad-adcs-offline-audit-verification/supporting/benchmark/logs/part-c-summary.json) / [`part-c-patched-summary.json`](papers/Security/ad-adcs-offline-audit-verification/supporting/benchmark/logs/part-c-patched-summary.json)

| Headline Metric / Claim | Paper Value | Source File | Source Field | Source Value | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Part A synthetic + repo CSR corpus | 15 fixtures | `part-a-csr-results.json` | array length | 15 | Verified |
| Part A `synth_upn_san_spoof.req` baseline Strict | `True` (0 warnings) | `part-a-csr-results.json` | `[14].StrictPolicy.IsValid` | `true` | Verified |
| Part A `synth_upn_san_spoof.req` PR #1 Strict | `False` | `part-a-csr-results-patched.json` | `[14].StrictPolicy.IsValid` | `false` | Verified |
| Part B baseline / patched Pester blocks | 10/10 (`1.75 s`) / 10/10 (`1.72 s`) | `part-b-pester.xml` / `part-b-patched-pester.xml` | `total`, `failures`, `time` | `10`, `0`, `1.7522` / `1.7192` | Verified |
| Part B `B1a` real ACL finding count (baseline vs. PR #4 `52d51f83`) | 0 vs. 1 (`PKI-ESC-001`) | `part-b-telemetry.json` / `part-b-patched-telemetry.json` | `[0].FindingCount` | `0` / `1` | Verified |
| Part B `B2-B10` published ADCS findings (baseline vs. PR #4 `52d51f83`) | 6 (incl. `0x00010000` FP) vs. 10 (0 FP) | `part-b-telemetry.json` / `part-b-patched-telemetry.json` | `[2].FindingCount` | `6` / `10` | Verified |
| Part B `B11a-B14` delegation sweep (baseline vs. PR #4 `52d51f83`) | 2 vs. 4 | `part-b-telemetry.json` / `part-b-patched-telemetry.json` | `[4].FindingCount` | `2` / `4` | Verified |
| Part B `B15a` AdminSDHolder real ACL (baseline vs. PR #4 `52d51f83`) | 0 vs. 1 (`AD-SDPROP-001`) | `part-b-telemetry.json` / `part-b-patched-telemetry.json` | `[6].FindingCount` | `0` / `1` | Verified |
| Part B `B17-B20` DCSync findings (baseline vs. PR #4 `52d51f83`) | 5 (incl. Deny FP & swapped GUIDs) vs. 4 (0 FP) | `part-b-telemetry.json` / `part-b-patched-telemetry.json` | `[8].FindingCount` | `5` / `4` | Verified |
| Part C baseline snapshots (`compliant`/`failing`/`partial`/`secret`) | `12/0/0`, `4/8/0`, `4/0/8`, exit `2` | `part-c-summary.json` | `[0..3].(ExitCode,Passed,Failed,Unknown)` | `0/12/0/0`, `1/4/8/0`, `1/4/0/8`, `2` | Verified |
| Part C patched `password_policy` + unit tests | exit `0` (`12/0/0`), `10/10` (`0.008s`) | `part-c-patched-summary.json` | `fixtures[1].ExitCode`, `unittest.exit_code` | `0`, `0` | Verified |

