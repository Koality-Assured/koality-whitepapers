#!/usr/bin/env python3
"""Verify empirical metric traceability between whitepapers and benchmark source data."""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent


def check_clean_slate_metrics() -> list[str]:
    errors: list[str] = []
    base_dir = REPO_ROOT / "papers/AI-Engineering/clean-slate-specialist-context"
    summary_path = base_dir / "supporting/benchmark/metrics/summary.json"
    paper_path = base_dir / "PAPER.md"

    if not summary_path.is_file():
        return [f"Missing metric summary file: {summary_path}"]
    if not paper_path.is_file():
        return [f"Missing paper file: {paper_path}"]

    try:
        data = json.loads(summary_path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"Could not parse {summary_path}: {exc}"]

    # Verify key fields
    try:
        token_reduction = data["key_findings"]["token_reduction_vs_fork_60k_pct"]
        clean_mean = data["by_condition"]["clean_slate"]["mean_cumulative_input_tokens"]
        fork60_mean = data["by_condition"]["fork_60k"]["mean_cumulative_input_tokens"]
        clean_oracle = data["by_condition"]["clean_slate"]["oracle_pass_rate_pct"]
        clean_collision = data["by_condition"]["clean_slate"]["distractor_collision_rate_pct"]
        fork60_collision = data["by_condition"]["fork_60k"]["distractor_collision_rate_pct"]
        fork60_oracle = data["by_condition"]["fork_60k"]["oracle_pass_rate_pct"]
        total_trials = data["total_trials"]
        task_variants = data["task_variants"]
    except KeyError as exc:
        return [f"{summary_path}: Missing expected key {exc}"]

    # Numerical expectations
    if not math.isclose(token_reduction, 99.722, abs_tol=0.01):
        errors.append(f"Unexpected token reduction in {summary_path}: {token_reduction}")
    if clean_mean != 655.33:
        errors.append(f"Unexpected clean_slate mean tokens: {clean_mean}")
    if fork60_mean != 235765.73:
        errors.append(f"Unexpected fork_60k mean tokens: {fork60_mean}")
    if clean_oracle != 100.0 or clean_collision != 0.0:
        errors.append("Unexpected clean_slate pass/collision rates")
    if fork60_collision != 46.67 or fork60_oracle != 53.33:
        errors.append("Unexpected fork_60k collision/pass rates")
    if total_trials != 75 or task_variants != 15:
        errors.append("Unexpected trials/variants count")

    # Paper text check
    paper_text = paper_path.read_text(encoding="utf-8")
    for cited in ["99.7220%", "655.33", "235,765.73", "100.0%", "53.33%", "46.67%"]:
        if cited not in paper_text:
            errors.append(f"PAPER.md does not cite expected headline figure: {cited}")

    return errors


def check_context_efficiency_metrics() -> list[str]:
    errors: list[str] = []
    base_dir = REPO_ROOT / "papers/AI-Engineering/context-efficiency-methods"
    summary_path = base_dir / "supporting/benchmark/metrics/summary.json"
    tooling_path = base_dir / "supporting/benchmark/metrics/tooling-suite-results.json"
    paper_path = base_dir / "PAPER.md"

    if not summary_path.is_file():
        return [f"Missing metric summary file: {summary_path}"]
    if not tooling_path.is_file():
        return [f"Missing tooling results file: {tooling_path}"]
    if not paper_path.is_file():
        return [f"Missing paper file: {paper_path}"]

    try:
        summary_data = json.loads(summary_path.read_text(encoding="utf-8"))
        tooling_data = json.loads(tooling_path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"Failed to parse JSON metrics: {exc}"]

    # Headroom summary checks
    try:
        headroom_mean = summary_data["overall"]["mean_headroom_tokens_saved_pct"]
        markers_found = summary_data["overall"]["gold_markers_found"]
        markers_total = summary_data["overall"]["gold_markers_total"]
        trials = summary_data["trials"]
        build_log = summary_data["categories"]["build_log_output"]["mean_headroom_tokens_saved_pct"]
        grep_hit = summary_data["categories"]["grep_hit_output"]["mean_headroom_tokens_saved_pct"]
        json_tool = summary_data["categories"]["json_tool_output"]["mean_headroom_tokens_saved_pct"]
    except KeyError as exc:
        errors.append(f"{summary_path}: Missing expected key {exc}")
    else:
        if headroom_mean != 86.53 or markers_found != 25 or markers_total != 25 or trials != 15:
            errors.append(f"Unexpected values in Headroom summary: {summary_data['overall']}")
        if not math.isclose(build_log, 97.52, abs_tol=0.01):
            errors.append(f"Unexpected build_log mean: {build_log}")
        if not math.isclose(grep_hit, 97.16, abs_tol=0.01):
            errors.append(f"Unexpected grep_hit mean: {grep_hit}")
        if not math.isclose(json_tool, 64.91, abs_tol=0.01):
            errors.append(f"Unexpected json_tool mean: {json_tool}")

    # Tooling suite checks
    try:
        qmd_correct = tooling_data["qmd"]["top_1_correct"]
        qmd_reduction = tooling_data["qmd"]["mean_selected_source_reduction_percent"]
        ast_reduction = tooling_data["ast_grep"]["result"]["byte_reduction_percent"]
        ast_markers = tooling_data["ast_grep"]["result"]["gold_markers_retained"]
        ast_selected = tooling_data["ast_grep"]["result"]["selected_bytes"]
        ast_source = tooling_data["ast_grep"]["result"]["source_bytes"]
        web_reduction = tooling_data["webfetch"]["mean_byte_reduction_percent"]
        web_markers = tooling_data["webfetch"]["gold_markers_retained"]
        prefix_bytes = tooling_data["prompt_prefix"]["result"]["declared_static_prefix_bytes"]
    except KeyError as exc:
        errors.append(f"{tooling_path}: Missing expected key {exc}")
    else:
        if qmd_correct != "4/4" or not math.isclose(qmd_reduction, 80.97, abs_tol=0.01):
            errors.append(f"Unexpected QMD results: {qmd_correct}, {qmd_reduction}")
        if ast_markers != "3/3" or ast_selected != 282 or ast_source != 758 or not math.isclose(ast_reduction, 62.80, abs_tol=0.01):
            errors.append(f"Unexpected ast-grep results")
        if web_markers != "15/15" or not math.isclose(web_reduction, 85.86, abs_tol=0.01):
            errors.append(f"Unexpected webfetch results: {web_markers}, {web_reduction}")
        if prefix_bytes != 216:
            errors.append(f"Unexpected prefix bytes: {prefix_bytes}")

    # Paper text check
    paper_text = paper_path.read_text(encoding="utf-8")
    for cited in ["86.53%", "80.97%", "62.80%", "85.86%", "216"]:
        if cited not in paper_text:
            errors.append(f"PAPER.md does not cite expected headline figure: {cited}")

    return errors


def check_zero_plaintext_vault_reveal_metrics() -> list[str]:
    """Verify Paper #3 headline values against its generated simulation summary."""
    errors: list[str] = []
    base_dir = REPO_ROOT / "papers/AI-Engineering/zero-plaintext-vault-reveal"
    summary_path = base_dir / "supporting/benchmark/metrics/summary.json"
    run_manifest_path = base_dir / "supporting/benchmark/run-manifest.json"
    paper_path = base_dir / "PAPER.md"

    if not summary_path.is_file():
        return [f"Missing metric summary file: {summary_path}"]
    if not paper_path.is_file():
        return [f"Missing paper file: {paper_path}"]
    if not run_manifest_path.is_file():
        return [f"Missing benchmark run manifest: {run_manifest_path}"]

    try:
        data = json.loads(summary_path.read_text(encoding="utf-8"))
        run_manifest = json.loads(run_manifest_path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"Could not parse {summary_path}: {exc}"]

    try:
        fixture_count = data["total_fixtures_evaluated"]
        status = run_manifest["status"]
        all_boundaries_passed = run_manifest["all_simulated_boundaries_passed"]
        boundary_rates = data["boundary_pass_rates"]
        leakage = data["sentinel_leakage_counts"]
        tokens = data["token_consumption_comparison"]
        string_timing = next(
            item for item in data["cryptographic_microbenchmarks"]
            if item["operation"] == "python_string_replacement_50kib_log"
        )
    except (KeyError, StopIteration, TypeError) as exc:
        return [f"{summary_path}: Missing or invalid expected metric: {exc}"]

    expected_boundaries = {
        "constructed_api_shaped_response",
        "simulated_mcp_tool_result",
        "python_variant_replacement",
        "constructed_prompt_history",
    }
    if fixture_count != 5 or status != "PASS" or all_boundaries_passed is not True:
        errors.append("Unexpected fixture count or simulated boundary status")
    if set(boundary_rates) != expected_boundaries or any(
        rate != "5/5 (100.0%)" for rate in boundary_rates.values()
    ):
        errors.append(f"Unexpected constructed boundary rates: {boundary_rates}")
    expected_leakage = {
        "naive_plaintext_literal_sentinel_appearances": 8,
        "sandbox_literal_sentinel_appearances": 0,
        "naive_plaintext_raw_credential_appearances": 10,
        "sandbox_raw_credential_appearances": 0,
    }
    if leakage != expected_leakage:
        errors.append(f"Unexpected constructed transcript counts: {leakage}")
    if (
        tokens.get("mean_naive_cumulative_input_tokens") != 326.6
        or tokens.get("mean_sandbox_cumulative_input_tokens") != 193.8
        or tokens.get("unweighted_mean_per_fixture_reduction_percentage") != "35.26%"
        or tokens.get("reduction_between_displayed_means_percentage") != "40.66%"
    ):
        errors.append(f"Unexpected constructed token metrics: {tokens}")
    if "exactly 50 KiB" not in string_timing.get("details", ""):
        errors.append("The Python string replacement timing is not labeled as exactly 50 KiB")

    paper_text = paper_path.read_text(encoding="utf-8")
    runner_path = base_dir / "supporting/benchmark/run_benchmark.py"
    if not runner_path.is_file():
        errors.append(f"Missing benchmark runner: {runner_path}")
    else:
        runner_text = runner_path.read_text(encoding="utf-8")
        if "tiktoken_load.read_file = _reject_tokenizer_cache_miss" not in runner_text:
            errors.append("Benchmark runner does not reject tokenizer cache-miss downloads")

    for cited in ["eight literal sentinel appearances", "ten raw credential appearances", "326.6", "193.8", "35.26%", "40.66%", "50 KiB"]:
        if cited not in paper_text:
            errors.append(f"PAPER.md does not cite expected bounded result: {cited}")
    if "does not call `llm-vault`" not in paper_text:
        errors.append("PAPER.md does not state the simulation scope limitation")

    return errors




def check_empirical_retrieval_cost_layers_metrics() -> list[str]:
    errors: list[str] = []
    base_dir = REPO_ROOT / "papers/AI-Engineering/empirical-retrieval-cost-layers"
    summary_path = base_dir / "supporting/benchmark/metrics/summary.json"
    paper_path = base_dir / "PAPER.md"
    runner_path = base_dir / "supporting/benchmark/run_benchmark.py"

    if not summary_path.is_file():
        return [f"Missing metric summary file: {summary_path}"]
    if not paper_path.is_file():
        return [f"Missing paper file: {paper_path}"]
    if not runner_path.is_file():
        return [f"Missing benchmark runner: {runner_path}"]

    try:
        data = json.loads(summary_path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"Could not parse {summary_path}: {exc}"]

    summary = data.get("summary", {})
    if summary.get("single_turn_arm_a_tokens") != 29662:
        errors.append(f"Unexpected single_turn_arm_a_tokens: {summary.get('single_turn_arm_a_tokens')}")
    if summary.get("single_turn_arm_b_tokens") != 11746:
        errors.append(f"Unexpected single_turn_arm_b_tokens: {summary.get('single_turn_arm_b_tokens')}")
    if summary.get("mean_token_savings_pct") != 60.4:
        errors.append(f"Unexpected mean_token_savings_pct: {summary.get('mean_token_savings_pct')}")
    if summary.get("net_cumulative_tokens_saved") != 179160:
        errors.append(f"Unexpected net_cumulative_tokens_saved: {summary.get('net_cumulative_tokens_saved')}")

    pricing = data.get("pricing", {})
    if pricing:
        errors.append("Unexpected provider pricing data: provider billing is outside this benchmark")

    paper_text = paper_path.read_text(encoding="utf-8")
    for cited in ["60.40%", "29,662", "11,746", "179,160", "provider API cache hits", "billed monetary savings"]:
        if cited not in paper_text:
            errors.append(f"PAPER.md does not cite expected result: {cited}")
    for removed in ["92.48%", "87.15%", "claude-3-5-sonnet", "Gemini 3.8 Flash"]:
        if removed in paper_text:
            errors.append(f"PAPER.md still contains removed provider-cost claim: {removed}")

    return errors


def check_commit_bound_proof_gates_metrics() -> list[str]:
    errors: list[str] = []
    base_dir = REPO_ROOT / "papers/AI-Engineering/commit-bound-proof-gates"
    summary_path = base_dir / "supporting/benchmark/metrics/summary.json"
    routing_path = base_dir / "supporting/benchmark/metrics/routing-metrics.json"
    blind_path = base_dir / "supporting/benchmark/metrics/blind-trial-results.json"
    paper_path = base_dir / "PAPER.md"

    for required in (summary_path, routing_path, blind_path, paper_path):
        if not required.is_file():
            return [f"Missing required Paper #6 artifact: {required}"]

    try:
        summary_data = json.loads(summary_path.read_text(encoding="utf-8"))
        routing_data = json.loads(routing_path.read_text(encoding="utf-8"))
        blind_data = json.loads(blind_path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"Could not parse Paper #6 JSON metrics: {exc}"]

    try:
        pg = summary_data["proof_gate_benchmark"]
        arms = pg["arms"]
        naive = arms["naive_status_only"]
        anc = arms["ancestry_only"]
        strict = arms["strict_commit_bound"]
        routing_clf = routing_data["classifiers"]
        blind_sum = blind_data["summary"]
    except KeyError as exc:
        return [f"Missing expected Paper #6 key: {exc}"]

    if pg.get("total_scenarios") != 31 or pg.get("total_gate_evaluations_per_arm") != 310:
        errors.append(f"Unexpected scenario/evaluation totals: {pg}")
    if strict.get("overall_accuracy_pct") != 100.0 or strict.get("fail_closed_rate_pct") != 100.0:
        errors.append(f"Unexpected strict_commit_bound accuracy: {strict}")
    if anc.get("overall_accuracy_pct") != 74.19 or anc.get("false_accept_rate_pct") != 28.57:
        errors.append(f"Unexpected ancestry_only metrics: {anc}")
    if naive.get("overall_accuracy_pct") != 29.03 or naive.get("false_accept_rate_pct") != 78.57:
        errors.append(f"Unexpected naive_status_only metrics: {naive}")
    if strict.get("latency", {}).get("p50_ms") != 104.0581:
        errors.append(f"Unexpected strict p50 latency: {strict.get('latency')}")
    if routing_clf.get("deterministic_boundary", {}).get("accuracy_pct") != 100.0:
        errors.append("Unexpected deterministic_boundary routing accuracy")
    if routing_clf.get("naive_file_count", {}).get("under_escalation_rate_pct") != 62.5:
        errors.append("Unexpected naive_file_count under_escalation_rate_pct")
    if (
        blind_sum.get("arm_b_blind", {}).get("block_verdicts") != 4
        or blind_sum.get("arm_a_non_blind", {}).get("block_verdicts") != 4
        or blind_sum.get("binary_block_verdict_delta_pct") != 0.0
        or blind_sum.get("arm_b_blind", {}).get("total_findings") != 15
        or blind_sum.get("arm_a_non_blind", {}).get("total_findings") != 14
    ):
        errors.append(f"Unexpected blind-trial summary metrics: {blind_sum}")

    paper_text = paper_path.read_text(encoding="utf-8")
    for cited in ["100.00%", "74.19%", "28.57%", "29.03%", "78.57%", "104.0581 ms", "62.50%", "4/4", "0.0%"]:
        if cited not in paper_text:
            errors.append(f"commit-bound-proof-gates PAPER.md missing expected metric: {cited}")

    return errors


def check_ad_adcs_offline_audit_verification_metrics() -> list[str]:
    """Verify Security AD/ADCS offline verification metrics against benchmark logs."""
    errors: list[str] = []
    base_dir = REPO_ROOT / "papers/Security/ad-adcs-offline-audit-verification"
    logs_dir = base_dir / "supporting/benchmark/logs"
    paper_path = base_dir / "PAPER.md"

    required_files = [
        paper_path,
        logs_dir / "part-a-csr-results.json",
        logs_dir / "part-a-csr-results-patched.json",
        logs_dir / "part-b-telemetry.json",
        logs_dir / "part-b-patched-telemetry.json",
        logs_dir / "part-c-summary.json",
        logs_dir / "part-c-patched-summary.json",
    ]
    for req in required_files:
        if not req.is_file():
            return [f"Missing required AD/ADCS artifact: {req}"]

    try:
        part_a_base = json.loads((logs_dir / "part-a-csr-results.json").read_text(encoding="utf-8"))
        part_a_patch = json.loads((logs_dir / "part-a-csr-results-patched.json").read_text(encoding="utf-8"))
        part_b_base = json.loads((logs_dir / "part-b-telemetry.json").read_text(encoding="utf-8"))
        part_b_patch = json.loads((logs_dir / "part-b-patched-telemetry.json").read_text(encoding="utf-8"))
        part_c_base = json.loads((logs_dir / "part-c-summary.json").read_text(encoding="utf-8"))
        part_c_patch = json.loads((logs_dir / "part-c-patched-summary.json").read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"Could not parse AD/ADCS log JSON: {exc}"]

    if len(part_a_base) != 15 or len(part_a_patch) != 15:
        errors.append(f"Expected 15 CSR fixtures in Part A logs, got {len(part_a_base)} / {len(part_a_patch)}")

    base_upn = next((x for x in part_a_base if x.get("Fixture") == "synth_upn_san_spoof.req"), None)
    patch_upn = next((x for x in part_a_patch if x.get("Fixture") == "synth_upn_san_spoof.req"), None)
    if not base_upn or not base_upn["StrictPolicy"]["IsValid"]:
        errors.append("Expected baseline synth_upn_san_spoof.req StrictPolicy.IsValid == True")
    if not patch_upn or patch_upn["StrictPolicy"]["IsValid"] is not False or patch_upn["DisallowUpnSanPolicy"]["IsValid"] is not False:
        errors.append("Expected patched synth_upn_san_spoof.req StrictPolicy/DisallowUpnSanPolicy IsValid == False")

    base_map = {item["ScenarioId"]: item["FindingCount"] for item in part_b_base}
    patch_map = {item["ScenarioId"]: item["FindingCount"] for item in part_b_patch}
    expected_base = {
        "B1a-ADCS-RealAclFidelity": 0,
        "B1b-ADCS-SingleTemplateStrictMode": 0,
        "B2-B10-ADCS-Published": 6,
        "B11a-B14-Delegation-DomainSweep": 2,
        "B15a-AdminSDHolder-RealAclFidelity": 0,
        "B17-B20-DCSync": 5,
    }
    expected_patch = {
        "B1a-ADCS-RealAclFidelity": 1,
        "B1b-ADCS-SingleTemplateStrictMode": 1,
        "B2-B10-ADCS-Published": 10,
        "B11a-B14-Delegation-DomainSweep": 4,
        "B15a-AdminSDHolder-RealAclFidelity": 1,
        "B17-B20-DCSync": 4,
    }
    for sid, val in expected_base.items():
        if base_map.get(sid) != val:
            errors.append(f"Part B baseline {sid}: expected {val}, got {base_map.get(sid)}")
    for sid, val in expected_patch.items():
        if patch_map.get(sid) != val:
            errors.append(f"Part B patched {sid}: expected {val}, got {patch_map.get(sid)}")

    if len(part_c_base) != 4 or part_c_base[0].get("Passed") != 12 or part_c_base[1].get("Failed") != 8:
        errors.append("Unexpected Part C baseline summary counts")
    if part_c_patch.get("unittest", {}).get("exit_code") != 0:
        errors.append("Expected Part C patched unittest exit_code == 0")

    paper_text = paper_path.read_text(encoding="utf-8")
    for cited in [
        "11/11",
        "15",
        "10/10",
        "PKI-ESC-001",
        "PKI-ESC-009",
        "AD-DELEG-001",
        "AD-SDPROP-001",
        "0x00000001",
        "0x00010000",
        "0x00080000",
        "0e10c968-78fb-11d2-90d4-00c04f79dc55",
        "a05b8cc2-17bc-4802-a710-e7c15ab866a2",
        "1131f6aa",
        "89e95b76",
        "be99efc1",
        "52d51f83",
    ]:
        if cited not in paper_text:
            errors.append(f"ad-adcs-offline-audit-verification PAPER.md missing expected metric/token: {cited}")

    return errors


def main() -> int:
    total_errors: list[str] = []

    print("Checking clean-slate specialist context metrics traceability...")
    errs1 = check_clean_slate_metrics()
    if errs1:
        total_errors.extend(errs1)
    else:
        print("  OK: clean-slate-specialist-context metrics fully verified.")

    print("Checking context-efficiency-methods metrics traceability...")
    errs2 = check_context_efficiency_metrics()
    if errs2:
        total_errors.extend(errs2)
    else:
        print("  OK: context-efficiency-methods metrics fully verified.")

    print("Checking zero-plaintext-vault-reveal metrics traceability...")
    errs3 = check_zero_plaintext_vault_reveal_metrics()
    if errs3:
        total_errors.extend(errs3)
    else:
        print("  OK: zero-plaintext-vault-reveal metrics fully verified.")

    print("Checking empirical-retrieval-cost-layers metrics traceability...")
    errs4 = check_empirical_retrieval_cost_layers_metrics()
    if errs4:
        total_errors.extend(errs4)
    else:
        print("  OK: empirical-retrieval-cost-layers metrics fully verified.")

    print("Checking commit-bound-proof-gates metrics traceability...")
    errs5 = check_commit_bound_proof_gates_metrics()
    if errs5:
        total_errors.extend(errs5)
    else:
        print("  OK: commit-bound-proof-gates metrics fully verified.")

    print("Checking ad-adcs-offline-audit-verification metrics traceability...")
    errs6 = check_ad_adcs_offline_audit_verification_metrics()
    if errs6:
        total_errors.extend(errs6)
    else:
        print("  OK: ad-adcs-offline-audit-verification metrics fully verified.")

    if total_errors:
        print(f"\nTraceability verification failed with {len(total_errors)} errors:", file=sys.stderr)
        for err in total_errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    print("\nAll whitepaper headline metrics successfully traced to benchmark JSON data.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
