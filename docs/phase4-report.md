# Phase 4 report: Advanced Enemy and Player AI

**Status: complete (closed).** Final build 0.4.1. The 4.7b tuning was reviewed and its revised criteria accepted. Real-device functional test: **passed, on the user's confirmation**: they installed 0.4.1 on their Android phone, played it, and reported that it ran fine. FPS, frame pacing, simulation time per tick, memory and temperature on the phone were **not independently reviewed**. The 0.4.1 Performance Test was not required for closure, and no report from it was reviewed. The host and emulated numbers in this report are not device data. Nothing is merged or deployed.

Accepted revised criteria (user decision, 4.7b review), measured against `tournament_4_7b.json`:
- Small Arena: Easy lowest, Expert highest; Normal and Hard tied within 75 Elo. Easy is lowest (1427). Normal and Hard differ by 59 Elo, so they count as tied. Expert is highest by mean score (681 vs 631 / 610 / 547), but **ties Normal on Elo (1544 = 1544)**.
- Ghost tiers: Hard is at least 15% more lethal than Easy and Normal at equal speeds. Measured 0.408 vs 0.342 / 0.333: **met** (+19% / +23%). Lethality rises with difficulty at each preset's speeds: 0.26 < 0.33 < 0.70, **met**.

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


## 4.7b Focused tuning iteration (after review)

One iteration, as requested. Bots run outside the simulation. The only simulation change is tier 2 (Hard) ghosts in v4 Arena: the v4 golden changed for the two Hard scenarios only, deliberately, and was re-frozen with 0.4.1. Classic, v2 and v3 are untouched; their golden files are unchanged.

### What changed
- **Expert and Hard play better, without new rules:**
  - **Route valuing (`routes`):** a goal is worth the pellets collected on the way to it, so the bot sweeps full corridors instead of hopping between single pellets. This replaces `clusters`.
  - **Orb control (`orb_control`, timed matches only):** orbs are worth more. In a 3-minute match, taking an orb takes a ghost chain and denies it to the rivals, and the detour is cheap. Hard +75, Expert +175.
  - **Race awareness (`race_aware`):** in Small Arena, which ends when the maze is empty, time is pellets. Orbs keep their base value, and the bot only takes quick hunts (a reserve of 100 charge ticks).
  - **Expert only:**
    - Chain-aware hunting: the next ghost is worth its chain points.
    - A ghost within 6 tiles outranks an orb.
    - Its lookahead goes from 40 to 18 tiles. With route valuing, a long lookahead sent it after distant pellet trails and it missed ghosts.
  - **Hard and Expert:** a fleeing ghost is chased only if the speed difference closes the gap before the charge ends.
  - **Rejected after measuring:**
    - Orb "baiting" (taking an orb when ghosts are near): Expert dropped to 68.5% against Normal.
    - A bigger hunting weight: it cost more pellets than it gained in ghosts.
- **Tier 2 ghosts (diagnosis and fix):**
  - Pacs are faster than ghosts (330 vs 300 at Normal), so chasing from behind never kills. Against these bots, nearly every death happened while the bot was boxed in and fleeing.
  - A pac hunted by two or more ghosts died 3–4× as often per tick as one hunted by a single ghost. But the old pincer sent helpers to the pac's next junctions without checking that they could get there first.
  - Now each helper takes a distinct junction within 10 tiles of the pac, away from the chaser. It prefers one it reaches *before* the pac at the real speeds, the tightest such one; otherwise the one it is least late for.
  - Up to 3 ghosts may share a pac before the spread cost applies.
  - During scatter, tier 2 keeps hunting a pac within 12 tiles (tiers 0–1: 6).
  - Tried and dropped: blocking the junction the pac is heading for first (no gain).

### Before → after (same harness and seeds; `results/phase4/tournament.json` → `tournament_4_7b.json`)

| Measure | Before | After | Target |
|---|---|---|---|
| Duel: Expert beats Normal | 68.5 % | **81.0 %** | ≥ 80 %: **met** |
| Duel Elo E / N / H / X | 1258 / 1499 / 1619 / 1624 | 1229 / 1433 / 1577 / 1761 | ordered: **met** (Expert beats Hard 84 %) |
| Large ladder Elo E / N / H / X (1 000 → 400 seeds) | 1364 / 1497 / 1560 / 1578 | 1284 / 1455 / 1617 / 1644 | ordered: **met** (Hard vs Expert 49 / 51) |
| Small Arena ladder Elo E / N / H / X (200 → 400 seeds) | 1461 / 1496 / 1441 / 1602 | 1427 / 1544 / 1485 / 1544 | ordered: **not met** |
| Small Arena mean score E / N / H / X | 544 / 586 / 538 / 682 | 547 / 631 / 610 / 681 | — |
| Ghost kills per bot-minute, equal speeds, tiers 0 / 1 / 2 | 0.32 / 0.34 / 0.33 | 0.34 / 0.33 / **0.41** | tier 2 hardest: **met** (+22 %); tier 0 ≈ tier 1 |
| Same, presets' speeds | 0.29 / 0.34 / 0.65 | 0.26 / 0.33 / 0.70 | — |

Checks on the final code:
- Stuck scan `--utility`: 0 episodes in 29 configs.
- Focused fuzz: 300 seeds on the Large map, every tier, 0 violations.
- Affected tests pass: bots, ghost AI, golden, relative fright, arena, large, session, server, replay, fuzz. UI flow: 69 checks.

### What is still not met, and proposed revised targets
- **Small Arena ordering.** Easy is lowest and Expert is joint highest, but Hard (1485) trails Normal (1544), which ties Expert. That match is a short race (about 45 pellets each) with four bots sharing one pellet pool. The pairwise results swing with seat interactions: changing *one* bot's profile moved other pairs by up to 0.2 in 160-seed samples. Easy, which never hunts, eats the most pellets (47 vs 40–43). **Proposed target:** on Small Arena, Easy lowest and Expert highest by mean score and Elo. Normal and Hard count as a statistical tie when they are within 75 Elo. On mean score the current order E < H < N < X is met, apart from that tie.
- **Tier 0 vs tier 1 at equal speeds.** Both are about 0.33 kills per bot-minute against UtilityBots. Tier 1's distinctions are path steering and multiplayer target spreading. Against these bots it does not kill more on its own, but it does against the reference bot (9.8 vs 8.7 per minute, 4.4). Making tier 1 trap like tier 2 would erase the difference between Normal and Hard. **Proposed target:** tier 2 is at least 15% more lethal than tiers 0 and 1 at equal speeds (measured: +22%). At the presets' speeds, kills rise strictly with the tier (measured: 0.26 < 0.33 < 0.70).

### Real-device test (to be run on the phone; nothing here is phone data)
The 0.4.1 performance test (main menu → Performance test, or `tools/android/run_perf_test.sh`) adds **`large_1v7_expert_full`**: Large Arena, 7 Expert bots, Hard ghosts, a full 180 s match. It reports:
- FPS and frame p50, p95, p99 and max, and frames over 25 ms;
- simulation, AI and total time per tick (average and p99);
- memory at the start and the peak;
- a 30-second timeline (FPS, frame p95, tick p50/p99, memory, and battery temperature if Android lets the app read it).

The report is copied to the clipboard. Please paste it back, and note how warm the phone felt and whether anything stuttered. As a dry run on the build host (virtual display, software rendering; **not device data**), the run finished: 180 s, 59.9 FPS average, tick 1.58 ms average (simulation 0.36 + AI 1.23 ms; AI p99 5.2 ms), memory 48.8 → 50.6 MB, with no growth across the timeline.

## Android build 0.4.1 (4.7b)

`build/android/pacman-arena-0.4.1-debug.apk` (git-ignored), versionCode 9, versionName 0.4.1. Signed (v2 and v3), and `apksigner verify` passes. SHA-256 `62cc84823a8814b7a32053ed89f3cceb9479ae43b5e01f826c1791812f4e02bd`. **Not run on a device.**

## Android build 0.4.0 (superseded)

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
