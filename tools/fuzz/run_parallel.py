#!/usr/bin/env python3
"""Runs the invariant fuzzer over many seeds in parallel Godot processes.

  python3 tools/fuzz/run_parallel.py --seeds 10000 --jobs 4 --out results/phase1/fuzz_10000_x86_64.json
  GODOT=/path/to/godot (default: godot on PATH)
"""
import argparse, json, os, subprocess, sys, time

ap = argparse.ArgumentParser()
ap.add_argument("--seeds", type=int, default=10000)
ap.add_argument("--start", type=int, default=0)
ap.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
ap.add_argument("--out", default="")
ap.add_argument("--runner", default="", help="prefix command, e.g. 'qemu-aarch64'")
ap.add_argument("--timed", action="store_true", help="Arena seeds run mode 2 (large_timed)")
ap.add_argument("--large", action="store_true", help="Arena seeds run mode 2 on arena:large_v1")
a = ap.parse_args()

godot = os.environ.get("GODOT", "godot")
root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
per = (a.seeds + a.jobs - 1) // a.jobs
procs = []
t0 = time.time()
for j in range(a.jobs):
    frm = a.start + j * per
    cnt = min(per, a.start + a.seeds - frm)
    if cnt <= 0:
        break
    cmd = a.runner.split() + [godot, "--headless", "--path", root, "-s", "tools/fuzz/run_fuzz.gd", "--", f"--from={frm}", f"--count={cnt}"] + (["--timed"] if a.timed else []) + (["--large"] if a.large else [])
    procs.append(subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True))

parts = []
for p in procs:
    out, _ = p.communicate()
    line = [l for l in out.splitlines() if l.startswith("FUZZ_RESULT ")]
    if not line:
        print(out[-3000:], file=sys.stderr)
        sys.exit("fuzz worker produced no result")
    parts.append(json.loads(line[0][len("FUZZ_RESULT "):]))

agg = {"seeds": a.seeds, "start": a.start, "jobs": len(parts), "wall_seconds": round(time.time() - t0, 1),
       "failures": [f for p in parts for f in p["failures"]]}
for k in ["ticks", "events", "levels_cleared", "classic_seeds", "ffa_seeds", "tuned_rulesets", "matches_ended"]:
    agg[k] = sum(p[k] for p in parts)
if a.timed or a.large:
    agg["timed_seeds"] = sum(p.get("timed_seeds", 0) for p in parts)
    agg["timed"] = True
if a.large:
    agg["large"] = True
agg["by_level"] = {}
for p in parts:
    for k, v in p["by_level"].items():
        agg["by_level"][k] = agg["by_level"].get(k, 0) + v
agg["arch"] = parts[0]["arch"]
agg["sim_version"] = parts[0]["sim_version"]
agg["game_seconds_simulated"] = round(agg["ticks"] / 30)
print(json.dumps(agg, indent=1))
if a.out:
    os.makedirs(os.path.dirname(a.out), exist_ok=True)
    with open(a.out, "w") as f:
        json.dump(agg, f, indent=1)
sys.exit(1 if agg["failures"] else 0)
