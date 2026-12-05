# Phase 1 report: deterministic core simulation (sim v2)

Branch `ccr-164bdcad-2r3scs` in both repositories; nothing merged to main.
GitHub Actions is **blocked by an account billing lock** (jobs are refused
before they start), so every result below comes from local runs in the build
container. Nothing was deployed to any server.

**Update (Phase 1 approved):** the real-device run **passed** on a Xiaomi
2312DRA50G (ARM64, Android 16), as reported by the project owner; see
`results/phase1/device_Xiaomi_2312DRA50G.md`. The per-stage JSON was not
attached, so device benchmark numbers are not recorded.

## 1. Implemented

| # | Requirement | Where | Notes |
|---|---|---|---|
| 1 | Android export pipeline | `export_presets.cfg`, CI job `android-apk` | Debug APK, arm64-v8a + armeabi-v7a, signed, no INTERNET permission, min API 24. Linux dedicated-server preset too. |
| 2 | Real device determinism tests | `scenes/device_tests.tscn`, `DeviceTestRunner`, `tools/android/run_device_tests.sh` | Built and run on x86_64, emulated ARM64 and 32-bit ARM; **not yet on a phone**. |
| 3 | Real device benchmarks | `SimBenchmark` (in the same screen) | 8 pacs + 8 ghosts, step p50/p90/p99/max, controllers, hashing. |
| 4 | Complete core rules | `src/core/sim/*`, `src/core/rules/ruleset.gd` | Ghost house + gate, staggered release, eyes return home, scatter/chase schedule (paused while powered), tunnel slowdown, frightened mode, bonus items, extra lives, level clear + next level, spawn shield, pellet slowdown (default off). |
| 5 | Cornering and grid movement | `src/core/sim/movement.gd` | Turn buffer (9 ticks), turns cost no distance, **late cornering** (200 units after a centre), immediate reversal, wall stop, gate only for ghosts going home or leaving. |
| 6 | Complete scoring | `Simulation.award()` | Pellet 10, orb 50, ghost chain 200/400/800/1600, bonus 100 × tier, level clear 1000 × level (max ×10), rival 500 + 10 % of victim's streak, extra life every 10 000 (Classic). Every award emits an event carrying its points. |
| 7 | Classic mode rules | `Modes.ClassicMode` | 3 lives, extra lives, endless levels (`level_source`), ghosts sent home when a single player respawns, ends when every pac is out of lives. |
| 8 | Crossing collisions | `Simulation.touched()` | Paths recorded as segments and sampled 8× per tick; contact = Manhattan distance < 512. Pass-through is impossible by construction and checked independently by the fuzzer. |
| 9 | Replay format v1 | `src/core/io/replay.gd` | Header, zstd body, SHA-256 trailer; config + ruleset bytes, level ref + checksum, run-length inputs, checkpoints every 300 ticks, final hash, end reason, scores. |
| 10 | Replay integrity / tamper tests | `ReplayVerifier`, `tests/unit/replay_test.gd` | 10 tests: corruption, bad lengths, changed/removed inputs, inflated score, forged hashes, foreign slot, input after the end, wrong sim version, wrong level, easier ruleset, bad checkpoints, early end. |
| 11 | Rule validation over ≥ 10 000 seeds | `InvariantFuzz`, `tools/fuzz/run_parallel.py` | 10 000 seeds, 10 invariants per tick, 0 violations (§3). |
| 12 | Simulation versioning + reference hashes | `SimVersion.SIM_VERSION = 2`, `golden/sim_v2.json`, Go `matchcfg.CurrentSimVersion` | v1 golden removed; Go↔GDScript ticket fixtures regenerated. |

Also:
* Test runner hardening: any engine/script error during a test now fails it, and a test file that does not compile counts as a failure (previously both could pass silently).
* Two speed-ups that do not change results (golden hashes identical): lazy collision sampling with a tile-distance pre-check, and precomputed per-tile open-direction masks.
* New test maze with a real ghost house, tunnel and bonus tile; an open arena without a house keeps the timer-respawn path covered.

## 2. Test results (local)

| Suite | x86_64 (native) | ARM64 (qemu-user) | 32-bit ARM (qemu-user) |
|---|---|---|---|
| Unit + determinism, 68 tests | **68 / 68 pass** (23 s) | **68 / 68 pass** (299 s) | — |
| Exported pack (= the APK's compiled scripts): determinism vs `sim_v2.json`, replays, 50 fuzz seeds | **pass** | **pass** | **pass** |
| Go (`go vet`, `go test -count=1`) | pass | — | — |

Tests by file: rules 22, movement 10, replay 10, simulation 7, math 6, server 6, ticket 3, golden 2, fuzz 2.

The Phase 0 server tests (multi-match host, tickets, bots, abandonment) all pass unchanged with sim v2. The Phase 0 network smoke test was re-run against sim v2 (`results/phase1/network_smoke.json`):

| Transport | Clients playing at end | Snapshot loss | Reconnect |
|---|---|---|---|
| ENet (40 ± 10 ms, 1 % loss) | 8 / 8 | 1.2 % | rejoined in 692 ms |
| Raw UDP (same impairment) | 8 / 8 | 0.9 % | rejoined in 182 ms |
| **ENet + DTLS** (direct, pinned self-signed cert) | 8 / 8 | 0 % | rejoined in 520 ms |

## 3. Invariant fuzzing

| Run | Seeds | Ticks | Violations |
|---|---|---|---|
| x86_64, final code | **10 000** | 5 578 529 (≈ 52 h of play) | **0** |
| ARM64 (qemu), final code | 1 000 | 550 800 | **0** |

Coverage of the 10 000: 3 294 Classic / 6 706 FFA; 3 349 with perturbed rulesets (speeds, windows, timers, schedules); levels 2 228 / 3 797 / 3 975 (8-player arena / small arena / open arena); 204 Classic level clears; 1 771 matches ran to their end condition; 683 841 events.

Invariants per tick: actors on legal tiles (I1, I2), item accounting (I3), score = sum of scoring events and never decreasing (I4), lives (I5), no pass-through along corridors (I6), eyes/house/respawn progress (I7), serialization and restore-and-continue equality (I8), end conditions (I9), replay verification on sampled seeds (I10).

Fuzzer validation: planted bugs were caught (score change without event: seed 3; collision radius 16: seed 0). Two fuzzer false positives were found and fixed in the fuzzer only: respawn-and-death in the same tick, and a ghost frightened earlier in the same tick by another pac's orb (see `09-testing-strategy.md` §4).

## 4. Real Android device results

**Passed** on Xiaomi 2312DRA50G (ARM64, Android 16), user-reported (no JSON attached). How it was run:
* APK `build/android/pacman-arena-phase1-debug.apk` (built from this commit; build steps in `android-device-testing.md`).
* Phone only: install → **Device tests** → **Quick**; the JSON report is copied to the clipboard.
* With adb: `tools/android/run_device_tests.sh` saves `results/phase1/device_<model>.json`.

Pass criteria: determinism `pass` (identical to `sim_v2.json`), replays `pass`, 0 fuzz violations, `bench_bot.step_us_p99` ≤ 1 000 µs.

## 5. Performance

`SimBenchmark`, one match with 8 pacs + 8 ghosts, 1 800 measured ticks, idle 4-vCPU Xeon @ 2.1 GHz, debug engine:

| Inputs | step mean | p50 | p90 | p99 | max | controllers | state hash |
|---|---|---|---|---|---|---|---|
| 8 bots (run 1 / run 2) | 210 / 238 µs | 209 / 219 µs | 266 / 318 µs | 335 / 615 µs | 425 / 2 326 µs | 114 / 130 µs | 36 / 49 µs |
| 8 scripted players | 172 / 181 µs | 169 / 171 µs | 215 / 241 µs | 277 / 348 µs | 447 / 1 596 µs | 8.5 / 9 µs | 29 / 39 µs |

Before the two speed-ups the scripted mean was 208 µs (same hashes). Isolated maxima above 1 ms are host scheduling noise; they are why p99, not max, is the budget metric.

Multi-match server bench (`tools/bench/sim_bench.gd`, 32 matches of 8 pacs + 4 ghosts, includes snapshot encoding): 167 µs per match-tick with network-style inputs (Phase 0: 191 µs), 410 µs with 8 server-side bots per match (Phase 0: 309 µs; the increase is in the bot controllers, not yet profiled, and is tracked as a Phase 4 AI item). These are build-host figures, not production capacity.

* Budget: step p99 ≤ 1 000 µs on a mid-range phone. The x86 numbers leave about a 3–4× margin. A real phone run must confirm it; GDScript on a mid-range ARM core is typically 1.5–3× slower than this host.
* Emulated ARM numbers (qemu) are 10–50× slower and are **not** performance data.
* Replay sizes (3 min, v1): 0.4 KB (Classic, 1 player) to 29 KB (8 bots, which press a key nearly every tick); 8 scripted players 8 KB.
* Server-side cost is unchanged in kind from Phase 0 (no capacity claims; Phase 0 build-host numbers are not production capacity).

## 6. Remaining risks

1. **Real-device determinism and performance are unverified.** The Android build uses a different compiler and libc than the Linux builds tested here; risk is low (integer-only simulation, SHA-256 hashing) but open until a phone run matches.
2. **CI is blocked** by the GitHub billing lock; the workflow (now with `fuzz-1000` and `android-apk` jobs) has never run. The `android-apk` job is untested.
3. **Bots are expensive** (~120 µs per tick for 8 `SimpleBot`s, more than half the simulation itself). This matters for offline Skirmish with 7 bots on a phone; addressed by AI work in Phase 4.
4. **APK size**: 57.7 MB debug build with two architectures; release builds will be smaller.
5. **Test mazes only**: the generator (Phase 3) must join the determinism suite and the fuzzer.
6. Ghost behaviour is tier 0 (corner scatter, nearest-pac chase); personalities and multiplayer target spreading are Phase 4.
7. Replay verification proves inputs → result, not that a human produced the inputs (unchanged from Phase 0).

## 7. Next phase (Phase 2: playable offline prototype)

Before starting: run the device tests on at least one real phone (ideally a mid-range and a low-end one) and add the reports to `results/phase1/`.

Phase 2 tasks, per `08-roadmap.md`:
1. `LocalSession` as a proper driver: fixed-step accumulator, pause, restart, level transitions, replay saved on exit.
2. Maze renderer (TileMap or batched drawing) and pellet MultiMesh; actor views with interpolation (including late-corner and tunnel cases).
3. HUD (score, lives, level, bonus), basic menus (main, pause, game over).
4. Input: swipe (threshold in dp) and optional D-pad, measured input-to-intent latency ≤ 1 frame.
5. On-device FPS/frame-time overlay; 60 FPS target with Classic on the test maze.
6. Original placeholder art and sounds (no references to existing games).
7. Exit: Classic playable on an Android device at 60 FPS; internal control-feel sign-off.
