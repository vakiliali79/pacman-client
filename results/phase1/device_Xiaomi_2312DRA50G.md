# Phase 1 real-device run: Xiaomi 2312DRA50G

* Device: Xiaomi 2312DRA50G, ARM64, Android 16.
* Build: `pacman-arena-phase1-debug.apk` (commit e3cdc3c).
* Result: **passed**, as reported by the project owner on 2026-12-03 when
  approving Phase 1 (determinism against `sim_v2.json`, replays, fuzz and
  benchmark stages of the Device tests screen).
* The JSON report was not attached to the approval, so the per-stage numbers
  (benchmark step p50/p99) are not recorded here. Re-running
  `tools/android/run_device_tests.sh` with the phone connected saves them as
  `device_<model>.json` next to this file.
