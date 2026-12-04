# Phase 4 report: Advanced Enemy and Player AI

Plan and per-step notes: `docs/phase4-plan.md`. Decisions: P1, P2, P3, P5 and P6 approved; P4 rejected (Classic keeps its ghost AI and gameplay in every version); P7 deferred (no procedural levels or new modes).

## What was built

| Step | Commit | Result |
|---|---|---|
| 4.0 | `f5600d1` | Simulation version 4: ghost tier in the ruleset (format 2), v4 Arena only. v2 and v3 behaviour and compatibility unchanged (v2: Classic and Small Arena; v3: modes 0–2). |
| 4.1 | `721178f` | Pathing services: `DistanceField` and `JunctionGraph`, cached per level. |
| 4.2 | `2fb00ae` | Ghost tier 1: shortest-path steering, four personalities. `golden/sim_v4.json`. |
| 4.3 | `219ced5` | Multiplayer targeting with hysteresis; relative fright (P3): ghosts flee only from nearby Charged pacs, and any Charged pac eats them. |
| 4.4 | `6f2b8ad` | Ghost tier 2: pincers. Against the reference bot (equal speeds): tiers 0 / 1 / 2 give 8.7 / 9.8 / 13.0 kills per minute. |
| 4.5 | `8692e28` | `UtilityBot` with `BotProfile`: 4 skills (Easy, Normal, Hard, Expert) × 4 styles. `SimpleBot` frozen as the reference. |
| 4.6 | `b0ac86e` | "AI skill" setting; v4 Arena opponents and server bots use `UtilityBot`. Backend `CurrentSimVersion` 4, with interop fixtures for v2, v3 and v4 (backend commit `510dd2a`, not deployed). |
| 4.7 | `1eb20e7`, `074eaf5` | Tournament harness and tuning (`results/phase4/tournament.json`). |
| 4.8 | `df7693d` + this commit | Fuzz over all tiers, 3.5–4× faster bots (same moves), v4 golden frozen, device runner checks v4, APK 0.4.0. |

## Exit criteria (measured, x86_64 host unless noted)

| Criterion | Status |
|---|---|
| v2/v3 compatibility preserved | **Met.** Golden v2/v3 hashes are unchanged; version and interop tests pass. Classic uses the legacy AI in v4 too (P4). |
| Ordering Easy < Normal < Hard < Expert | **Met on the Large map.** Ladder Elo (1 000 seeds): 1364 < 1497 < 1560 < 1578. Duels: 1258 < 1499 < 1619 ≈ 1624. **Not met on Small Arena**, where Hard ranks below Easy and Normal. |
| Expert beats Normal ≥ 80 % | **Not met.** 68.5 % in duels, 61.9 % in the 4-way ladder. |
| Ghost tier 2 hardest | **Met with the presets' speeds:** tiers 0 / 1 / 2 give 0.29 / 0.34 / 0.65 kills per bot-minute against UtilityBots. **Not met at equal speeds:** all three tiers give 0.32–0.34. Against the reference bot the tiers separate clearly (4.4). |
| Pressure: no pac above ⌈6/2⌉ hunters for > 10 s | **Met** (max 2.3 s). |
| No stuck pacs or ghosts | **Met.** Stuck scan with `--utility`: 0 episodes in 29 configs. |
| Fuzz | **Met.** 3 × 1 000 seeds (default, timed, large); every ghost tier, UtilityBots mixed in; 0 violations. |
| Tick ≤ 1 ms with 1 + 7 bots and 6 ghosts **on the target phone** | **Not measured: no device reachable.** Host means are in the table below. |
| Large 1 + 7 holds 60 FPS on the phone | **Not measured: no device reachable.** |

### Host tick cost (`results/phase4/perf_host.json`; Large map, 8 pacs = 1 scripted + 7 UtilityBots, 6 ghosts; 3 seeds × 1 800 ticks)

| Ghost tier | Bot skill | Simulation, mean / p99 | 7 bots, mean / p99 |
|---|---|---|---|
| 0 | Normal | 170 / 341 µs | 444 / 1525 µs |
| 0 | Expert | 173 / 342 µs | 779 / 4544 µs |
| 1 | Normal | 175 / 310 µs | 415 / 1578 µs |
| 1 | Expert | 198 / 416 µs | 801 / 5050 µs |
| 2 | Normal | 183 / 356 µs | 429 / 1759 µs |
| 2 | Expert | 182 / 296 µs | 765 / 4798 µs |

Simulation plus bots averages under 1 ms per tick on this host. Before the 4.8 speedups the 7 bots cost 1.4 ms (Normal) and 2.6 ms (Expert). The p99 spikes come from several bots replanning on the same tick. A phone is slower than this host, so **the 1 ms device budget is at risk with Expert bots** and must be measured on the device. If it is missed there, the next lever is to spread bot replanning across ticks. That changes bot moves, so it would need a tournament rerun.

## 4.8 verification

- Full suite: **193 / 193** on the final code. UI flows: 69 / 69 and 126 / 126 checks. Backend: `go vet` and `go test` pass.
- `golden/sim_v4.json` is **frozen with 0.4.0**. The 4.8 speedups changed no hash: the v4 golden still matches. UtilityBot moves are also unchanged: the final hashes of 4 mixed 8-bot matches are identical before and after.
- Device test runner: now checks the v4 golden and the v4 replay round trips. x86_64 from source: PASS. ARM64 (exported 0.4.0 pack, Linux template, qemu-user): **PASS**. Determinism matches the v2, v3 and v4 golden files, all replays verify, and 20 fuzz seeds are clean (`results/phase4/exported_pack_arm64_qemu.json`). Its "budget exceeded" timing comes from the emulated CPU and is not performance data. This is not a run on Android or Bionic.
- Media: `results/phase4/media_4_8/` (real game scene, Large Arena 1 + 7, Normal UtilityBot opponents; includes a Charged frame showing relative fright).

## Android build 0.4.0

`build/android/pacman-arena-0.4.0-debug.apk` (git-ignored), versionCode 8, versionName 0.4.0. Signed (v2 and v3), and `apksigner verify` passes.
SHA-256 `057065bfcf4328840d4c39dfd759a9bc12dd0eba7ec526f2e59579aff0d477ed`. **Not run on a device.**

## Manual device checklist (for the user; nothing here has been run)

1. Install over 0.3.0. Settings and the leaderboard are kept, and the app starts.
2. Classic, all difficulties: ghosts and gameplay look exactly as in 0.3.0 (P4).
3. Small Arena and Large Arena with each AI skill (Easy, Normal, Hard, Expert) and each difficulty. Opponents move sensibly and never freeze in corners.
4. Eat a power orb in an Arena match. Only nearby ghosts turn away from you, and they look frightened to you only. They still chase opponents who are not Charged.
5. Hard difficulty: ghosts visibly cut off escape routes (pincers).
6. Large 1 + 7 on Expert: turn on Settings → FPS overlay. Note average FPS and any stutter (target 60).
7. Optional, with adb: `tools/android/run_device_tests.sh`. The determinism stage now includes v4 and must PASS on the phone.
8. Pause, resume, background the app, and rotate the screen during a v4 Arena match.

## Limitations

- The two bot-strength targets above are not met. Expert's earlier 75 % came from stepping into ghosts' paths, and fixing that removed the edge.
- At equal speeds the ghost tiers do not separate against the new bot.
- All timing numbers are from the build host, not a phone.
- Nothing is merged or deployed.
