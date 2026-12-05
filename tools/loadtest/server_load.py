#!/usr/bin/env python3
"""Arena Server load test: one server process, M concurrent 8-player matches
(ENet, loopback), client swarms in separate processes (<= 8 matches each).
Measures per step: server CPU % of one core, RSS, tick time p99, client
input->ack p99, snapshot loss. usage: server_load.py GODOT OUT.json [M ...]
"""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../nettest"))
from proc_sampler import Sampler

G, OUT = sys.argv[1], sys.argv[2]
STEPS = [int(x) for x in sys.argv[3:]] or [0, 1, 8, 16, 32, 64]
PROJ = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))
TMP = "/tmp/claude-0/load"
os.makedirs(TMP, exist_ok=True)
WARMUP, MEASURE = 8, 30
results = []
for m in STEPS:
    port = 7900
    srv = subprocess.Popen([G, "--headless", "--path", PROJ, "-s", "src/server/server_main.gd", "--", "--transport=enet",
                            f"--port={port}", "--stats-every=5", f"--stats-file={TMP}/srv_{m}.json"],
                           stdout=open(f"{TMP}/srv_{m}.log", "w"), stderr=subprocess.STDOUT)
    time.sleep(2.5)
    swarms = []
    left, k = m, 0
    while left > 0:
        n = min(8, left)
        left -= n
        out = f"{TMP}/swarm_{m}_{k}.json"
        if os.path.exists(out):
            os.remove(out)
        nice = ["nice", "-n", "19"] if os.environ.get("NICE_CLIENTS") == "1" else []
        swarms.append((subprocess.Popen(nice + [G, "--headless", "--path", PROJ, "-s", "tools/loadtest/client_swarm.gd", "--",
                        "--transport=enet", f"--port={port}", f"--matches={n}", "--players=8",
                        f"--duration={WARMUP + MEASURE + 2}", f"--out={out}", f"--label=load{m}-{k}"],
                        stdout=open(f"{TMP}/swarm_{m}_{k}.log", "w"), stderr=subprocess.STDOUT), out))
        k += 1
    time.sleep(WARMUP)
    s = Sampler(srv.pid)
    s.start()
    t_end = time.time() + MEASURE
    while time.time() < t_end:
        s.poll()
        time.sleep(1)
    proc = s.stop()
    try:
        load1 = float(open("/proc/loadavg").read().split()[0])
    except Exception:
        load1 = None
    stats = json.load(open(f"{TMP}/srv_{m}.json")) if os.path.exists(f"{TMP}/srv_{m}.json") else {}
    for p, _ in swarms:
        p.wait(timeout=120)
    cl = [json.load(open(o)) for _, o in swarms if os.path.exists(o)]
    srv.terminate(); srv.wait()
    r = {"matches": m, "players": m * 8, "server": proc, "host_loadavg_1m": load1, "host_cpus": os.cpu_count(),
         "clients_niced": os.environ.get("NICE_CLIENTS") == "1",
         "server_tick_all_us_p99": stats.get("tick_all_us_p99"), "server_tick_all_us_max": stats.get("tick_all_us_max"),
         "sim_step_us_avg": stats.get("sim_step_us_avg"), "server_matches_seen": stats.get("matches"),
         "server_wire_sent_Bps": None,
         "clients_playing": sum(c["playing_at_end"] for c in cl),
         "client_input_to_ack_p99_ms_worst": max([c["input_to_ack_ms"]["p99"] for c in cl], default=None),
         "client_snapshot_loss_pct_worst": max([c["snapshot_loss_pct"] for c in cl], default=None),
         "client_down_Bps_wire": cl[0]["per_client_down_Bps"]["wire"] if cl else None,
         "client_up_Bps_wire": cl[0]["per_client_up_Bps"]["wire"] if cl else None}
    results.append(r)
    print(json.dumps(r), flush=True)
    json.dump(results, open(OUT, "w"), indent=1)
    time.sleep(2)
