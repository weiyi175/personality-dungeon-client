# RL Session Alert Rules

This file defines the first-pass alert checks for the RL Session metrics pipeline.

## Rules

- A run must emit at least one metrics event.
- `metrics_summary.csv` must not contain any row with `error_count > 0`.
- Today's JSONL logs must include at least one `godot_smoke_metric` event.
- If `reports/phase2_batch_summary.json` exists, `failed` must be `0`.

## Validation command

```powershell
python .\scripts\check_rl_session_alerts.py
```

## Expected success output

```text
ALERT CHECK PASSED
events=<n> rows=<m>
```
