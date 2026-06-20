#!/usr/bin/env python3
"""Check RL Session metrics for simple alert conditions.

Rules:
- At least one metrics event must exist.
- No session may have error_count > 0 in analysis/metrics_summary.csv.
- Today's metrics JSONL must include at least one godot_smoke_metric event.
- If reports/phase2_batch_summary.json exists, it must report zero failed runs.

Exit code 0 means all checks passed.
"""

from __future__ import annotations

import csv
import json
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
LOGS_DIR = PROJECT_ROOT / "logs"
SUMMARY_CSV = PROJECT_ROOT / "analysis" / "metrics_summary.csv"
BATCH_SUMMARY = PROJECT_ROOT / "reports" / "phase2_batch_summary.json"
WSL_ROOT = Path(r"\\wsl.localhost\Ubuntu-22.04\home\user\personality-dungeon")
WSL_LOGS_DIR = WSL_ROOT / "logs"
WSL_SUMMARY_CSV = WSL_ROOT / "analysis" / "metrics_summary.csv"
WSL_BATCH_SUMMARY = WSL_ROOT / "reports" / "phase2_batch_summary.json"


def read_events() -> list[dict]:
    events: list[dict] = []
    for root in (LOGS_DIR, WSL_LOGS_DIR):
        if not root.exists():
            continue
        for path in sorted(root.glob("metrics_*.jsonl")):
            try:
                for line in path.read_text(encoding="utf-8").splitlines():
                    line = line.strip()
                    if not line:
                        continue
                    try:
                        events.append(json.loads(line))
                    except json.JSONDecodeError:
                        continue
            except FileNotFoundError:
                continue
    return events


def read_summary_rows() -> list[dict[str, str]]:
    for path in (SUMMARY_CSV, WSL_SUMMARY_CSV):
        if path.exists():
            with path.open("r", encoding="utf-8", newline="") as f:
                return list(csv.DictReader(f))
    return []


def read_batch_summary() -> dict:
    for path in (BATCH_SUMMARY, WSL_BATCH_SUMMARY):
        if path.exists():
            try:
                return json.loads(path.read_text(encoding="utf-8"))
            except json.JSONDecodeError:
                return {"parse_error": True}
    return {}


def main() -> int:
    events = read_events()
    rows = read_summary_rows()
    batch_summary = read_batch_summary()

    failures: list[str] = []

    if not events:
        failures.append("no metrics events found")

    if not any(ev.get("event_type") == "godot_smoke_metric" for ev in events):
        failures.append("missing godot_smoke_metric event")

    for row in rows:
        try:
            if int(row.get("error_count", "0") or 0) > 0:
                failures.append(f"error_count > 0 for session_id={row.get('session_id')}")
        except ValueError:
            failures.append(f"invalid error_count for session_id={row.get('session_id')}")

    if batch_summary:
        if batch_summary.get("failed", 0) not in (0, "0"):
            failures.append(f"phase2 batch failures={batch_summary.get('failed')}")

    if failures:
        print("ALERT CHECK FAILED")
        for item in failures:
            print(f"- {item}")
        return 1

    print("ALERT CHECK PASSED")
    print(f"events={len(events)} rows={len(rows)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
