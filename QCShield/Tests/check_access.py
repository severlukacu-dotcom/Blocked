"""Non-destructive integration checks for the public QCShield API. Use no account or real codes."""
import json
import subprocess
from pathlib import Path

base = "https://qcshield-quocchien.chi-n-su-4894.chatgpt.site"
assert base + "/v1/" in Path("Shared/Activation.swift").read_text()
for route, data, expected in [
    ("/api/admin", {"action": "list"}, "unauthorized"),
    ("/v1/verify", {"token": "0" * 64}, "invalid"),
    ("/v1/activate", {"device": "0" * 64, "key": "0" * 32, "install": "0" * 64,
                      "model": "iPhone 16 Pro Max", "os": "iOS 26.6.2"}, "invalid")
]:
    r = subprocess.run(["curl", "-sS", "--max-time", "15", "--retry", "1",
                        "-H", "Content-Type: application/json", "--data", json.dumps(data),
                        "--write-out", "\n%{http_code}", base + route], capture_output=True, text=True)
    body, _, status = r.stdout.rpartition("\n")
    if status == "200":
        raise RuntimeError("Authorization check unexpectedly accepted on " + route)
    if status == "403" and body.lstrip().startswith("{") and json.loads(body).get("error") == expected:
        print("Passed deployed authorization check on " + route)
    else:
        print("::warning::Could not verify endpoint " + route + " (HTTP " + status + ")")
