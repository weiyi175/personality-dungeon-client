#!/usr/bin/env python3
import json
import os
import sys
from urllib import error, request

base_url = os.environ.get("RL_API_BASE_URL", "http://127.0.0.1:8000").rstrip("/")
url = sys.argv[1] if len(sys.argv) > 1 else f"{base_url}/rl_sessions/initialize"
payload = {
	"n_players": int(os.environ.get("N_PLAYERS", "4")),
	"n_rounds": int(os.environ.get("N_ROUNDS", "200")),
	"burn_in": int(os.environ.get("BURN_IN", "50")),
	"seed": int(os.environ.get("SEED", "42")),
}

data = json.dumps(payload).encode("utf-8")
req = request.Request(url, data=data, headers={"Content-Type": "application/json"}, method="POST")

try:
	with request.urlopen(req, timeout=10) as resp:
		body = resp.read().decode("utf-8", errors="replace")
		print(resp.status)
		print(body)
except error.HTTPError as exc:
	print(exc.code)
	print(exc.read().decode("utf-8", errors="replace"))
	raise SystemExit(exc.code)
except error.URLError as exc:
	print(f"ERR {exc}")
	raise SystemExit(1)
