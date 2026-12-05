#!/usr/bin/env python3
"""Phase 0 transport comparison: ENet vs custom UDP vs Nakama realtime socket.

For each transport x network scenario: start an Arena Server, an impairment
proxy (unless 'lan'), and 8 clients in one match for DURATION seconds with a
silent drop + reconnect of one client. Collects client metrics and server/Nakama
CPU + RSS.  usage: compare_transports.py --godot PATH --out results.json
"""
import argparse, json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from proc_sampler import Sampler

SCENARIOS = {
    "lan":      dict(delay=0, jitter=0, loss=0.0),
    "good_4g":  dict(delay=30, jitter=5, loss=0.0),
    "mobile":   dict(delay=50, jitter=15, loss=0.01),
    "poor":     dict(delay=80, jitter=25, loss=0.03),
}

ap = argparse.ArgumentParser()
ap.add_argument("--godot", required=True)
ap.add_argument("--project", default=os.path.abspath(os.path.join(os.path.dirname(__file__), "../..")))
ap.add_argument("--out", required=True)
ap.add_argument("--duration", type=int, default=60)
ap.add_argument("--transports", default="enet,udp,nakama")
ap.add_argument("--scenarios", default=",".join(SCENARIOS))
ap.add_argument("--nakama-pid", type=int, default=0)
a = ap.parse_args()
TMP = "/tmp/claude-0/nettest"
os.makedirs(TMP, exist_ok=True)
results = []

for transport in a.transports.split(","):
    for scen in a.scenarios.split(","):
        p = SCENARIOS[scen]
        server_port = 7790
        info = f"{TMP}/nk_{transport}_{scen}.txt"
        srv = subprocess.Popen([a.godot, "--headless", "--path", a.project, "-s", "src/server/server_main.gd", "--",
                                f"--transport={transport}", f"--port={server_port}", "--stats-every=5",
                                f"--stats-file={TMP}/srv_{transport}_{scen}.json", f"--nakama-info-file={info}"],
                               stdout=open(f"{TMP}/srv_{transport}_{scen}.log", "w"), stderr=subprocess.STDOUT)
        time.sleep(2.5)
        target = 7350 if transport == "nakama" else server_port
        connect_port = target
        proxy = None
        if scen != "lan":
            connect_port = 9100
            proxy = subprocess.Popen([sys.executable, os.path.join(os.path.dirname(__file__), "impair_proxy.py"),
                                      "--mode", "tcp" if transport == "nakama" else "udp", "--listen", str(connect_port),
                                      "--target", str(target), "--delay-ms", str(p["delay"]), "--jitter-ms", str(p["jitter"]),
                                      "--loss", str(p["loss"])], stdout=open(f"{TMP}/proxy_{transport}_{scen}.log", "w"))
            time.sleep(1)
        out = f"{TMP}/swarm_{transport}_{scen}.json"
        if os.path.exists(out):
            os.remove(out)
        swarm = subprocess.Popen([a.godot, "--headless", "--path", a.project, "-s", "tools/loadtest/client_swarm.gd", "--",
                                  f"--transport={transport}", f"--port={connect_port}", "--players=8", "--matches=1",
                                  f"--duration={a.duration}", "--reconnect=1", f"--nakama-info-file={info}", f"--out={out}",
                                  f"--label={transport}/{scen}"],
                                 stdout=open(f"{TMP}/swarm_{transport}_{scen}.log", "w"), stderr=subprocess.STDOUT)
        time.sleep(3)  # let everyone join before sampling
        s_srv = Sampler(srv.pid); s_srv.start()
        s_nk = Sampler(a.nakama_pid) if (transport == "nakama" and a.nakama_pid) else None
        if s_nk: s_nk.start()
        while swarm.poll() is None:
            s_srv.poll()
            if s_nk: s_nk.poll()
            time.sleep(1)
        srv_res = s_srv.stop()
        nk_res = s_nk.stop() if s_nk else None
        time.sleep(6)   # allow server to notice the dropped clients after swarm exit
        srv.terminate(); srv.wait()
        if proxy: proxy.terminate(); proxy.wait()
        r = json.load(open(out)) if os.path.exists(out) else {"error": "no swarm result"}
        try:
            r["server_stats"] = json.load(open(f"{TMP}/srv_{transport}_{scen}.json"))
        except Exception:
            pass
        lost = [l for l in open(f"{TMP}/srv_{transport}_{scen}.log") if l.startswith("PEER_LOST")]
        r["server_first_peer_lost"] = lost[0].strip() if lost else None
        r["server_process"] = srv_res
        if nk_res: r["nakama_process"] = nk_res
        r["scenario"] = dict(name=scen, **p)
        results.append(r)
        print(json.dumps({k: r.get(k) for k in ("label", "input_to_ack_ms", "rtt_ms", "snapshot_loss_pct", "snapshot_gap_ms", "per_client_down_Bps", "reconnects", "server_first_peer_lost")}), flush=True)
        json.dump(results, open(a.out, "w"), indent=1)
