#!/usr/bin/env python3
"""Run the phase 2 headless smoke test multiple times and summarize results.

Usage:
  python scripts/run_phase2_batch.py --runs 3
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_GODOT = r"C:\Program Files (x86)\Godot_v4.6.2-stable_win64\Godot_v4.6.2-stable_win64.exe"
DEFAULT_SCRIPT = "res://scripts/phase2_headless_test.gd"
DEFAULT_API_BASE = os.environ.get("PHASE2_API_BASE_URL", "http://172.31.143.82:8000")


def run_once(godot_exe: str, api_base: str) -> dict:
    cmd = [
        godot_exe,
        "--headless",
        "--path",
        str(PROJECT_ROOT),
        "--script",
        DEFAULT_SCRIPT,
    ]
    env = os.environ.copy()
    env["PHASE2_API_BASE_URL"] = api_base
    proc = subprocess.run(cmd, capture_output=True, env=env)
    output = (proc.stdout or b"").decode("utf-8", errors="replace") + (proc.stderr or b"").decode("utf-8", errors="replace")
    report_line = next((line for line in output.splitlines() if line.startswith("PHASE2_TEST_REPORT=")), "")
    report = {}
    if report_line:
        try:
            report = json.loads(report_line.split("=", 1)[1])
        except json.JSONDecodeError:
            report = {"parse_error": report_line}
    return {
        "returncode": proc.returncode,
        "report": report,
        "output": output,
    }


def summarize(results: list[dict]) -> dict:
    passed = 0
    failed = 0
    for result in results:
        report = result.get("report", {})
        ok = bool(report.get("checkpoint_1_init")) and bool(report.get("checkpoint_2_5_steps")) and bool(report.get("checkpoint_3_end_detected")) and bool(report.get("checkpoint_4_reset_ui"))
        if result.get("returncode", 1) == 0 and ok:
            passed += 1
        else:
            failed += 1
    return {
        "runs": len(results),
        "passed": passed,
        "failed": failed,
        "results": results,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--godot", default=DEFAULT_GODOT)
    parser.add_argument("--api-base", default=DEFAULT_API_BASE)
    parser.add_argument("--out", default=str(PROJECT_ROOT / "reports" / "phase2_batch_summary.json"))
    args = parser.parse_args()

    results = []
    for i in range(args.runs):
        print(f"[batch] run {i + 1}/{args.runs}")
        result = run_once(args.godot, args.api_base)
        results.append(result)
        print(result["output"].strip())

    summary = summarize(results)
    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"Wrote summary to {out_path}")
    print(json.dumps({"runs": summary["runs"], "passed": summary["passed"], "failed": summary["failed"]}, ensure_ascii=False))
    return 0 if summary["failed"] == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
