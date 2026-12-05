#!/usr/bin/env bash
# Runs the Phase 1 device tests (still in the Phase 2 build) on a USB-connected Android phone and pulls the
# report. Needs adb (Android platform-tools) and USB debugging enabled.
#
#   tools/android/run_device_tests.sh [path/to.apk] [quick|extended]
#
# Writes results/phase1/device_<model>.json and prints a summary.
set -euo pipefail
cd "$(dirname "$0")/../.."
APK="${1:-build/android/pacman-arena-phase2-debug.apk}"
PLAN="${2:-quick}"
PKG="dev.codename.pacmanarena.proto"
ADB="${ADB:-adb}"
TIMEOUT_S="${TIMEOUT_S:-1800}"

n=$("$ADB" devices | awk 'NR>1 && $2=="device"' | wc -l)
if [ "$n" -ne 1 ]; then
  echo "Connect exactly one device with USB debugging enabled (found $n)." >&2
  "$ADB" devices >&2
  exit 2
fi
model=$("$ADB" shell getprop ro.product.model | tr -d '\r')
safe=$(echo "$model" | tr -c 'A-Za-z0-9._-' '_' | sed 's/_*$//')
echo "Device: $model ($("$ADB" shell getprop ro.product.cpu.abi | tr -d '\r'), Android $("$ADB" shell getprop ro.build.version.release | tr -d '\r'))"

"$ADB" install -r "$APK" >/dev/null
"$ADB" shell am force-stop "$PKG"
# autorun marker (debug builds allow run-as); remove any previous report
"$ADB" shell run-as "$PKG" sh -c "'mkdir -p files && rm -f files/device_results.json && touch files/autorun'"
[ "$PLAN" = "extended" ] && "$ADB" shell run-as "$PKG" sh -c "'echo 1000 > files/autorun'"
"$ADB" logcat -c || true
"$ADB" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
echo "Running ($PLAN). Keep the phone unlocked; this takes a few minutes..."

start=$(date +%s)
mkdir -p results/phase1
out="results/phase1/device_${safe}.json"
while true; do
  if "$ADB" exec-out run-as "$PKG" cat files/device_results.json > "$out.tmp" 2>/dev/null && [ -s "$out.tmp" ]; then
    break
  fi
  if [ $(( $(date +%s) - start )) -gt "$TIMEOUT_S" ]; then
    echo "Timed out. Last log lines:" >&2
    "$ADB" logcat -d -s godot | tail -40 >&2
    exit 3
  fi
  sleep 5
done
"$ADB" shell run-as "$PKG" rm -f files/autorun
python3 - "$out.tmp" "$out" "$model" "$("$ADB" shell getprop ro.soc.model | tr -d '\r')" "$("$ADB" shell getprop ro.build.version.release | tr -d '\r')" <<'PY'
import json, sys
src, dst, model, soc, android = sys.argv[1:6]
r = json.load(open(src))
r["adb"] = {"model": model, "soc": soc, "android": android}
json.dump(r, open(dst, "w"), indent=1)
b = r["bench_bot"]
print(f"determinism: {'PASS' if r['determinism']['pass'] else 'FAIL ' + str(r['determinism']['mismatches'])}")
print(f"replays:     {'PASS' if r['replay']['pass'] else 'FAIL'}")
print(f"fuzz:        {r['fuzz']['seeds']} seeds, {len(r['fuzz']['failures'])} violations")
print(f"benchmark:   step p50 {b['step_us_p50']} us, p99 {b['step_us_p99']} us (budget {b['budget_us']} us) -> {'OK' if b['within_budget'] else 'EXCEEDED'}")
print(f"saved {dst}")
sys.exit(0 if r["pass"] else 1)
PY
rm -f "$out.tmp"
