#!/usr/bin/env python3
"""Requirement A end-to-end: Nakama (+arena plugin) orchestrating external
headless Godot Arena Servers. Assumes Nakama is running with the plugin and
ARENA_TICKET_SECRET=e2e-secret, http_key=defaulthttpkey (local dev values).

Steps: start 2 Arena Servers that self-register -> 8 users matchmake ->
allocation + tickets via notifications -> ENet connect + play -> reconnect
lookup RPC -> kill the allocated Arena Server -> sweeper aborts the match ->
abort notifications -> lookup returns inactive.
"""
import json, os, subprocess, sys, time, urllib.request

G = sys.argv[1]
PROJ = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))
TMP = "/tmp/claude-0/e2e"
os.makedirs(TMP, exist_ok=True)
FLAG = f"{TMP}/killed.flag"
if os.path.exists(FLAG):
    os.remove(FLAG)


def fleet():
    req = urllib.request.Request("http://127.0.0.1:7350/v2/rpc/arena_fleet_status?http_key=defaulthttpkey&unwrap=true", data=b"{}", method="POST")
    with urllib.request.urlopen(req, timeout=5) as r:
        return json.loads(r.read())


servers = {}
for i, port in enumerate((7801, 7802)):
    servers[port] = subprocess.Popen([G, "--headless", "--path", PROJ, "-s", "src/server/server_main.gd", "--",
        "--transport=enet", f"--port={port}", f"--server-id=e2e-{i+1}", "--register", "--secret=e2e-secret",
        "--http-key=defaulthttpkey", "--capacity-slots=64", "--stats-every=60"],
        stdout=open(f"{TMP}/arena_{port}.log", "w"), stderr=subprocess.STDOUT)
time.sleep(4)
f = fleet()
print("fleet after start:", [(s["server_id"], s["Status"], s["port"]) for s in f])
assert len(f) == 2 and all(s["Status"] == "active" for s in f), "servers did not register"

out = f"{TMP}/e2e.json"
cli = subprocess.Popen([G, "--headless", "--path", PROJ, "-s", "tools/e2e/orchestration_e2e.gd", "--",
                        "--users=8", f"--out={out}", f"--killed-flag={FLAG}"],
                       stdout=open(f"{TMP}/e2e_client.log", "w"), stderr=subprocess.STDOUT)
deadline = time.time() + 40
while time.time() < deadline and "E2E_PLAYING" not in open(f"{TMP}/e2e_client.log").read():
    time.sleep(0.5)
time.sleep(2)
f = fleet()
busy = [s for s in f if s.get("matches")]
print("fleet while playing:", [(s["server_id"], s["players"], s.get("matches")) for s in f])
victim = busy[0]["port"]
print("killing arena server on port", victim, "(SIGKILL, simulated crash)")
servers[victim].kill()
open(FLAG, "w").write("1")
kill_t = time.time()
cli.wait(timeout=90)
report = json.load(open(out))
report["fleet_after_crash"] = [(s["server_id"], s["Status"]) for s in fleet()]
report["killed_port"] = victim
print(json.dumps(report, indent=1))
for p in servers.values():
    p.kill()
json.dump(report, open(sys.argv[2], "w"), indent=1)
ok = report.get("matched_and_playing") and report.get("abort_reason") == "server_dead" and report["active_match_after_abort"].get("active") is False
sys.exit(0 if ok else 1)
