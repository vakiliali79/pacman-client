#!/usr/bin/env bash
# Runs the Phase 2 performance test (real game screens on autopilot: Classic
# solo, then Arena with 7 AI opponents) on a USB-connected Android phone and
# pulls the frame-time report. Needs adb and USB debugging enabled.
#
#   tools/android/run_perf_test.sh [path/to.apk]
#
# Writes results/phase2/perf_<model>.json and prints a summary. Exit code 0
# means both runs averaged >= 57 fps with frame-time p95 <= 20 ms.
set -euo pipefail
cd "$(dirname "$0")/../.."
APK="${1:-build/android/pacman-arena-phase2-debug.apk}"
PKG="dev.codename.pacmanarena.proto"
ADB="${ADB:-adb}"
TIMEOUT_S="${TIMEOUT_S:-600}"

n=$("$ADB" devices | awk 'NR>1 && $2=="device"' | wc -l)
if [ "$n" -ne 1 ]; then
  echo "Connect exactly one device with USB debugging enabled (found $n)." >&2
  exit 2
fi
model=$("$ADB" shell getprop ro.product.model | tr -d '\r')
safe=$(echo "$model" | tr -c 'A-Za-z0-9._-' '_' | sed 's/_*$//')
echo "Device: $model, Android $("$ADB" shell getprop ro.build.version.release | tr -d '\r')"

"$ADB" install -r "$APK" >/dev/null
"$ADB" shell am force-stop "$PKG"
"$ADB" shell run-as "$PKG" sh -c "'mkdir -p files && rm -f files/perf_results.json files/autorun && touch files/autorun_perf'"
"$ADB" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
echo "Running (about 2 minutes). Keep the phone unlocked and the screen on..."

start=$(date +%s)
mkdir -p results/phase2
out="results/phase2/perf_${safe}.json"
while true; do
  if "$ADB" exec-out run-as "$PKG" cat files/perf_results.json > "$out.tmp" 2>/dev/null && [ -s "$out.tmp" ]; then
    break
  fi
  if [ $(( $(date +%s) - start )) -gt "$TIMEOUT_S" ]; then
    echo "Timed out. Last log lines:" >&2
    "$ADB" logcat -d -s godot | tail -40 >&2
    exit 3
  fi
  sleep 5
done
python3 - "$out.tmp" "$out" "$model" "$("$ADB" shell getprop ro.soc.model | tr -d '\r')" <<'PY'
import json, sys
src, dst, model, soc = sys.argv[1:5]
r = json.load(open(src))
r["adb"] = {"model": model, "soc": soc}
json.dump(r, open(dst, "w"), indent=1)
for name, s in r["runs"].items():
    print(f"{name:13s} {s['fps_avg']:5.1f} fps  frame p50 {s['frame_ms_p50']} / p95 {s['frame_ms_p95']} / p99 {s['frame_ms_p99']} ms  "
          f">25 ms {s['frames_over_25ms_pct']} %  sim {s['sim_step_ms_avg']} ms  draws {s['draw_calls_avg']}")
print(("PASS" if r["pass"] else "BELOW TARGET") + f"  -> saved {dst}")
sys.exit(0 if r["pass"] else 1)
PY
rm -f "$out.tmp"
