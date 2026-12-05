# Phase 3 report: Arena `large_timed`

Design: `docs/phase3-design.md` (approved, revision 3, commit `afbc343`). Each subphase is added here as it is completed.

## 3.0 Baseline freeze

Status: **done; waiting for review.** No gameplay, simulation, UI, backend or golden-file change. Phase 3.1 is not started.

This step records the unchanged 0.2.2 code (`SIM_VERSION` 2, code as of `874a616`), so every later subphase can be checked against it (design §7.1).
- Host: Linux x86-64, Godot 4.7.2 (not device data).
- Data:
  - `results/phase3/baseline.json`: the summary;
  - `results/phase3/baseline_capture.json`: the raw capture;
  - `results/phase3/fuzz_1000_seeds.json`: the stress-test output.
- Tool: `tools/phase3/baseline_capture.gd`, which only drives and reads the existing code.

### Results
| Item | Result |
|---|---|
| Five recorded simulation fingerprints (`tests/determinism/golden/sim_v2.json`, read only) | **all 5 match**: every field (final hash, tick chain, checkpoints, scores, events, inputs, replay size, ticks) |
| Test suite | **98 passed, 0 failed** |
| Stress test, 1 000 seeds | **0 failures, 550 800 ticks** (65 446 events); failures and ticks identical to the Phase 2 runs |
| UI walkthrough | **30 checks** headless, **31 checks** under Xvfb with screenshots; 0 failed, 0 errors |
| Small Arena maze `test:arena_8p` | checksum **`b2226b8df8d8e9ba`**, 21x19, 176 items, 8 spawns |
| Reproducibility | the capture run twice → **byte-identical** JSON |

**Fingerprints** (final / tick chain):

| Scenario | Final | Tick chain |
|---|---|---|
| `classic_scripted` | `219802abcb4b1bb9` | `de7200232ac625c9` |
| `ffa2_scripted` | `b0937c428e5f8783` | `4f19162e8e740fb1` |
| `ffa4_mixed` | `cbf8edf43b68e918` | `9f0ba83ab3d32918` |
| `ffa8_bots` | `e6c60cf2a852e98a` | `7ed1448a81e3f241` |
| `ffa8_scripted` | `2661f8aa24650af5` | `246f22756aae2107` |

**Level checksums:** `classic:v1` 21b7445c9eb48466, `classic_maze_b` d79b26dae62b94bc, `test:arena_8p` b2226b8df8d8e9ba, `test:arena_small` 5beaf231354aeeb4, `test:open_arena` a231e9f717de95e3.

### Reference runs (full state hashed after every tick)

| Run | Drivers | Ticks | Final | Tick chain |
|---|---|---|---|---|
| `classic_4p_normal_bots` (seed 3101) | SimpleBot.with_skill (game bots) | 5400 | `9b06411a08c8400f` | `b087da3856a04308` |
| `small_arena_8p_normal_bots` (seed 3102) | SimpleBot.with_skill (game bots) | 182 (match ended: maze empty) | `e4e93bb0c8733689` | `b2418a436317c3a4` |
| `small_arena_8p_normal_scripted` (seed 3102) | ScriptedController | 5400 | `212bc3d505dabb89` | `f41284d752cc1096` |

- **Limitation, reported rather than worked around:** a 5 400-tick Small Arena run **cannot** be driven by the shipped game bots. The Phase 2.2 rule ends a Small Arena match when the maze is empty, which the bots do at tick 182 here.
  - The 5 400-tick Small Arena reference is therefore driven by `ScriptedController`, the seeded input generator the golden suite uses.
  - The bot-driven run is recorded too, to its natural end.
  - The Classic run with 4 game bots does reach 5 400 ticks.

### Small Arena bot-driven matches (`GameSession`, `GameSetup.arena(difficulty, 7)`, autopilot, played to the end)
| Difficulty | Seed | Ticks | End | Final | Tick chain | Scores (slot 0 … 7) |
|---|---|---|---|---|---|---|
| Easy | 3200 | 166 | maze empty | `b3b6d878c96691da` | `439d604ad559d9b8` | 260 450 360 60 420 80 180 210 |
| Hard | 3202 | 179 | maze empty | `89824fbee1f2f1cd` | `4e7bd2938f1ab9d2` | 620 1425 480 110 100 150 320 340 |
| Normal | 3201 | 222 | maze empty | `b745ba79c17623e9` | `60ae28a10e37607b` | 1506 1318 1161 270 370 200 310 200 |

### Replay fixtures (`tests/fixtures/replays/`, recorded through `GameSession` with the 0.2.2 code)
| File | Bytes | SHA-256 | `sim_version` | Ticks | Verify | Re-recorded identical |
|---|---|---|---|---|---|---|
| `classic_normal_3rivals_s3301.parp` | 11268 | `0b6e3f9462cc28d0…` | 2 | 5400 | **ok** | yes |
| `small_arena_normal_1v7_s3302.parp` | 1092 | `38a685f386ff5de7…` | 2 | 167 | **ok** | yes |

Both files are read back from disk and verified with `ReplayVerifier`. Both are Normal difficulty, so they also pass the default, leaderboard-style check. On every capture run, recording again with the same seed gives the same bytes.
- **Classic:** 4 pacs (you + 3 rivals); stopped at 5 400 ticks, while still running.
- **Small Arena:** 1 + 7; played to the end (maze empty).

### Reference screenshots
Screenshots 04–13 (Classic 04–10 and 13, Small Arena 11–12) are copied unchanged from `docs/images/phase2/` (as committed) into `results/phase3/reference_screens/`, with SHA-256 values in `baseline.json`. The originals are untouched, and the folder has a `.gdignore`.

**Limitation:**
- Screenshots of the unchanged code are **not pixel-reproducible**. Two fresh Xvfb runs differ from each other inside the maze area: up to about 7 800 px (0.8 %) in portrait and about 40 000 px (4–5 %) in landscape. Menus and settings are identical.
- Animations (power-orb and fruit pulses, bite pulses) and the interpolation between ticks follow wall-clock frame time.
- Consequence for the design's 3.4b check ("screenshots identical to the 0.2.2 shots"):
  - It cannot be met with today's capture as a strict pixel match.
  - When 3.4b is reached, I will propose how to compare: for example, a fixed-time capture mode, or a comparison that masks the animated layers. That proposal comes for your approval; the approved design is not changed here.
  - The Classic and Small Arena hash and replay checks (design §7.1) are exact and are not affected.

### Files
- Added:
  - `tools/phase3/baseline_capture.gd`;
  - `results/phase3/baseline.json`, `baseline_capture.json`, `fuzz_1000_seeds.json`;
  - `results/phase3/reference_screens/` (10 PNG + `.gdignore`);
  - `tests/fixtures/replays/` (2 `.parp`);
  - this report.
- Changed: none outside these.

### Reproduce
```
godot --headless -s tools/phase3/baseline_capture.gd -- --out=/tmp/b.json   # expect BASELINE OK, identical to results/phase3/baseline_capture.json
godot --headless -s tests/run_tests.gd
GODOT=godot python3 tools/fuzz/run_parallel.py --seeds 1000 --jobs 4 --out /tmp/fuzz
godot --headless -s tools/ui/ui_flow.gd
```

## 3.1 Timed mode and simulation version 3

Authorized after the 3.0 approval. Scope: new game mode 2 (`MODE_ARENA_TIMED`,
the `large_timed` rules), `SIM_VERSION = 3` with version 2 still accepted,
explicit rejection of unknown modes and invalid version/mode pairs, ranking
by score then collected items (exact ties share a rank), independent v3
golden scenarios. Not in scope and not started: the Large Arena map, camera
follow, minimap, UI/HUD, item respawn, GhostBrain/bot changes (3.2 and later).

### What changed
- **Version rules** (`src/core/version.gd`): `SIM_VERSION = 3`, `SUPPORTED = [2, 3]`.
  `SimVersion.check(version, mode)` gives `""`, `sim_version_mismatch`
  (version not 2 or 3), `unknown_mode` (mode not 0/1/2) or
  `mode_not_in_version` (mode 2 with version 2). Version 2 allows modes 0
  and 1, version 3 allows 0, 1 and 2.
- **Applied everywhere a config enters**: `Simulation` (an invalid config
  gives an inert simulation with `config_error` set; it never steps),
  `ReplayVerifier` (header and config), `MatchTicket` (server tickets).
  `Modes.create` no longer falls back for an unknown id (returns `null`).
- **Mode 2** (`Modes.ArenaTimedMode`): ends only with `END_TIME` after exactly
  `match_ticks` ticks (5 400 = 180 s at 30 TPS with the default ruleset); an
  empty maze does not end it and nothing is respawned. Per-pac collected
  item counter (pellets + power pellets) via a new `GameMode.on_item_collected`
  hook. `placements` = score desc, items desc, slot; `ranks` = competition
  ranking, equal (score, items) share the rank.
- **State**: `SimState.items_collected`, serialized as a trailer only when
  non-empty (only mode 2), so mode 0/1 states serialize byte-for-byte as
  before.
- **Tests/tools**: v3 golden suite and file, fuzz `--timed` with two new
  invariants (I9 timed end rule, I11 counter = item events), device test
  runner covers v2, v2-stamped-3 and v3.

### Changed files
- Modified (16): `src/core/version.gd`, `src/core/rules/match_config.gd`,
  `src/core/sim/game_mode.gd`, `src/core/sim/modes.gd`,
  `src/core/state/sim_state.gd`, `src/core/sim/simulation.gd`,
  `src/core/io/replay_verifier.gd`, `src/net/match_ticket.gd`,
  `src/diagnostics/determinism_suite.gd`, `src/diagnostics/device_test_runner.gd`,
  `src/diagnostics/invariant_fuzz.gd`, `tools/determinism/run_suite.gd`,
  `tools/fuzz/run_fuzz.gd`, `tools/fuzz/run_parallel.py`,
  `tools/phase3/baseline_capture.gd` (two functions made `static` so tests
  can call them; output unchanged), `tests/determinism/golden_test.gd`.
- Added: `tests/determinism/golden/sim_v3.json`,
  `tests/integration/arena_timed_test.gd`, `tests/integration/version_compat_test.gd`
  (+ Godot `.uid` files), `results/phase3/fuzz_1000_seeds_3_1_default.json`,
  `results/phase3/fuzz_1000_seeds_3_1_timed.json`.
- Not modified: `tests/determinism/golden/sim_v2.json`, the 3.0 baseline files,
  the replay fixtures, GhostBrain, bots, levels, UI, backend.

### Results (x86_64, Godot 4.7.2 headless)
| Check | Result |
|---|---|
| Test suite (`tests/run_tests.gd`) | **114 passed, 0 failed** (98 existing + 16 new) |
| v2 golden, configs stamped 2 | identical to `sim_v2.json` (all fields) |
| v2 golden scenarios stamped 3 | identical states, hashes, chains, events, inputs (see limitation 5) |
| `sim_v2.json` regenerated | byte-identical to the committed file; file unmodified |
| v3 golden (`sim_v3.json`) | regenerated twice: byte-identical |
| ARM64 (qemu user-mode) | v2 and v3 golden suites equal the committed files |
| 0.2.2 replay fixtures | SHA-256 unchanged; both verify (all-difficulty and default verifier) |
| Classic / Small Arena vs 3.0 baseline | 3 reference runs + 3 bot matches: every tick-chain, checkpoint, final hash, score, event count, placement identical |
| 3.0 capture tool re-run | `golden`, `levels`, `reference_runs`, `small_arena_bot_matches` identical; differs only in `code` string and fixture re-recording (limitation 4) |
| Fuzz, 1 000 seeds, default | identical to `fuzz_1000_seeds.json` except `sim_version` and wall time: 550 800 ticks, 65 446 events, 0 failures |
| Fuzz, 1 000 seeds, `--timed` | 0 failures; 552 699 ticks, 65 525 events, 666 timed seeds |
| Fuzz, 1 000 seeds, `--timed`, ARM64 (qemu) | identical to the x86 run except `arch` and wall time |
| UI flow (`tools/ui/ui_flow.gd`) | PASS, 30 checks, 0 failed |

New tests:
- `arena_timed_test.gd`: exact 5 400-step termination on every difficulty
  (one `MATCH_ENDED`, at step 5 400; a 300-tick ruleset ends at 300);
  emptied maze keeps running to 5 400 (the same inputs in FFA end early
  with `END_ITEMS`); ranking order and shared ranks ([2,2,1,4], [1,1,1,1],
  [1,1,3,3], deaths ignored); counter = pellet+power events every tick and
  survives serialize/restore; difficulty presets; v3 replay round trip and
  five tamper cases; 40-seed determinism (twice + mid-run restore).
- `version_compat_test.gd`: version/mode table; unknown mode never runs;
  verifier and ticket rules; a 0.2.2 reader rejects every mode 2 artifact;
  stored v2 fixtures verify; Classic/Small Arena equal the 3.0 baseline.

### v3 golden scenarios (`sim_v3.json`)
All end at tick 5 400 with `END_TIME`.

| Scenario | Map | Items left | Ranks | Final hash (prefix) | Tick chain |
|---|---|---|---|---|---|
| timed2_scripted | test:arena_8p | 58 | 2,1 | b933fa526fff95eb | 62260be954dd0b46 |
| timed8_scripted | test:arena_8p | 5 | 3,7,5,8,6,1,4,2 | e6e50b5cad41863d | 445c652e846a2fa6 |
| timed8_bots | test:arena_8p | 5 | 3,7,8,2,4,1,5,6 | 57b96bdc02493f46 | 592c34be1654f441 |
| timed4_mixed | test:arena_8p | 5 | 4,1,2,3 | fc1e477b15c967c1 | 764a8452f4e03ddf |
| timed2_bots_emptied | test:open_arena | 0 | 1,2 | ba29d7160d47744c | a2746b95f2c112e9 |

### Limitations
1. **v3 golden map.** Design §4.4 puts the v3 goldens on `arena:large_v1`;
   that map is 3.2 work, so 3.1's scenarios run on the existing test mazes.
   3.2 would add map scenarios to `sim_v3.json` additively (existing v3
   entries unchanged). Flagged for review.
2. **Server build vs backend.** `server_main.gd` heartbeats now report
   sim_version 3 while the backend's `CurrentSimVersion` stays 2 until 3.6,
   so the current backend would not allocate a server from this build.
   Nothing deployed; backend e2e not run.
3. **32-bit ARM** not tested (no armhf Godot binary); device run planned in 3.7.
   ARM64 checked under qemu user-mode emulation, not on hardware.
4. **3.0 capture tool** run on this build reports `BASELINE FAIL` because new
   recordings are stamped version 3, so a re-recorded fixture is no longer
   byte-identical to the stored v2 file (the stored fixtures themselves
   are unchanged and still verify). Expected;
   the test compares the deterministic sections instead.
5. **`replay_bytes`** is excluded only from the "v2 scenarios stamped 3"
   comparison: the zstd-compressed replay size depends on the version value
   (e.g. 386 vs 384 bytes). Every state hash, chain, event and input matches,
   and the plain v2 comparison still checks all fields.
6. CI blocked (billing); all results above are local runs.

### Reproduce
```
godot --headless -s tests/run_tests.gd
godot --headless -s tools/determinism/run_suite.gd -- /tmp/v2.json          # == golden/sim_v2.json
godot --headless -s tools/determinism/run_suite.gd -- /tmp/v3.json --v3     # == golden/sim_v3.json
GODOT=godot python3 tools/fuzz/run_parallel.py --seeds 1000 --jobs 4 --out /tmp/f
GODOT=godot python3 tools/fuzz/run_parallel.py --seeds 1000 --jobs 4 --timed --out /tmp/ft
godot --headless -s tools/ui/ui_flow.gd
```

## 3.2 Large Arena map

Authorized after the 3.1 approval. Scope: the dedicated map `arena:large_v1`
(29 × 37), its validation, Large Arena v3 golden scenarios, and the 3.2
measurements (tile scale, clear time). Not in scope and not started: camera
follow, minimap, HUD/UI, item respawn, AI changes (GhostBrain, bots),
session wiring (`GameSetup.arena_large()` is 3.4), backend.

**Review status:** implementation commit `8067a18`. The map layout was
reviewed and **approved** (ASCII review per design §2.2), and the Xiaomi
landscape tile size was **accepted** (see "Tile scale"). The layout is
frozen as `arena:large_v1`, checksum `760855754e93546c`. Any later change
gets a new ref (§2.3).

### The map (`src/levelgen/arena_mazes.gd`, ref `arena:large_v1`)
Original hand-made layout, mirrored left/right. Digits are the pac spawns by
slot (0 = human), `G` ghost spawns, `-` gate, `o` power orbs, `B` bonus tile,
`_` empty path.
```
#############################
#...........................#
#o##.##.##.###.###.##.##.##o#
#.##.##.##.###.###.##.##.##.#
#...........................#
#.##.##.#############.##.##.#
#.##.##.#############.##.##.#
#...........................#
####.##.##4###.###6##.##.####
####.##o##.###.###.##o##.####
.....##...............##.....
#.##.#####.#######.#####.##.#
#.##0#####.#######.#####2##.#
#............._.............#
####.##.######_######.##.####
####.##._____________.##.####
####.##.##_###-###_##.##.####
####.##.##_#__G__#_##.##.####
####....##_#G_G_G#_##....####
####.##.##_#######_##.##.####
####.##.______B______.##.####
####.##.######_######.##.####
####.##.######_######.##.####
#............._.............#
#.##3#####.#######.#####1##.#
#.##.#####.#######.#####.##.#
.....##...............##.....
####.##o##.###.###.##o##.####
####.##.##7###.###5##.##.####
#...........................#
#.##.##.#############.##.##.#
#.##.##.#############.##.##.#
#...........................#
#.##.##.##.###.###.##.##.##.#
#o##.##.##.###.###.##.##.##o#
#...........................#
#############################
```

| Property | Value |
|---|---|
| Size | **29 × 37** (no fallback; `arena:large_v1b` not created) |
| Level checksum | **`760855754e93546c`** |
| Items | **408**: 400 pellets + 8 power orbs |
| Walkable tiles (pacs) | 455; 88 junctions |
| Dead ends / open 2 × 2 blocks | 0 / 0 |
| Worst junction gap along a corridor | 6 steps (rule ≤ 6) |
| Ghost house | rows 16–19, gate (14, 16), exit (14, 15), 4 ghost spawns (14, 17), (12, 18), (14, 18), (16, 18), interior of 10 tiles closed to pacs |
| Tunnels | rows 10 and 26 (horizontal wrap; house rows are 16–19) |
| Power orbs | (1, 2), (27, 2), (7, 9), (21, 9), (7, 27), (21, 27), (1, 34), (27, 34) |
| Bonus tile | (14, 20), directly under the house |
| Items per quadrant (TL, TR, BL, BR) | 96, 96, 96, 96 |

Spawns (rules: ≥ 8 steps to the nearest spawn, ≥ 10 to the house exit,
items within 12 steps differ by ≤ 15 %):

| Slot | Tile | Nearest spawn (steps) | House exit (steps) | Items within 12 | Nearest-spawn items |
|---|---|---|---|---|---|
| 0 | (4, 12) | 12 | 13 | 100 | 50.00 |
| 1 | (24, 24) | 12 | 19 | 100 | 50.00 |
| 2 | (24, 12) | 12 | 13 | 100 | 50.00 |
| 3 | (4, 24) | 12 | 19 | 100 | 50.00 |
| 4 | (10, 8) | 10 | 11 | 98 | 52.00 |
| 5 | (18, 28) | 10 | 23 | 98 | 52.00 |
| 6 | (18, 8) | 10 | 11 | 98 | 52.00 |
| 7 | (10, 28) | 10 | 23 | 98 | 52.00 |

- Minimum separation **10** (≥ 8); minimum distance to the exit **11** (≥ 10).
- Items within 12 steps: 98–100, spread **2.0 %** (≤ 15 %).
- Nearest-spawn territory (items closer to one spawn than any other, ties shared): 50–52, spread **4.0 %**. This is an extra check, not a design rule. A first spawn set passed every design rule with 0 % spread on the 12-step count, but its inner spawns owned only 37 items against 65 for the corners. The final set was chosen to pass both checks.
- Slot order: 1 + 1 uses two diagonally opposite spawns, 1 + 3 the four outer spawns, 1 + 7 all eight.

### Golden scenarios (`sim_v3.json`, added)
Four Large Arena scenarios were added; the file grew by 170 lines with 0 removed. The five 3.1
scenarios and `sim_v2.json` are byte-identical (regenerated outputs compared).
All four end at tick 5 400 with `END_TIME`; two empty the maze early and keep running.

| Scenario | Ticks | Items left | Ranks | Items collected | Final hash | Tick chain |
|---|---|---|---|---|---|---|
| large_timed2_scripted | 5400 | 129 | 2,1 | 163,116 | 56a87b57eb5426d0 | 6d8515e75b32d9ba |
| large_timed4_mixed | 5400 | 0 | 2,1,4,3 | 71,232,48,57 | b60f78605152e4ac | 6753ae911cbe0289 |
| large_timed8_bots | 5400 | 0 | 5,7,2,7,3,4,5,1 | 33,31,74,31,65,59,33,82 | 92eeb4b938210133 | 2f4fa6df93302518 |
| large_timed8_scripted | 5400 | 4 | 6,7,2,5,8,4,1,3 | 42,38,63,62,29,59,25,86 | f31bfb4510f34d7c | ce4432c2c468ff7d |

`large_timed8_bots` has real shared ranks (5, 5 and 7, 7).

### Results (x86_64, Godot 4.7.2 headless)
| Check | Result |
|---|---|
| Test suite | **126 passed, 0 failed** (114 from 3.1 + 12 new map tests) |
| v2 golden | `sim_v2.json` unmodified; regenerated output byte-identical |
| v3 golden | 5 existing entries unchanged; regenerated twice → byte-identical file |
| ARM64 (qemu user-mode) | v2 (5) and v3 (9) scenarios identical to the committed files |
| Classic / Small Arena vs 3.0 baseline | identical (version_compat test); Classic and test-maze checksums equal the 3.0 values |
| Fuzz 1 000 seeds, default and `--timed` | identical to the 3.1 results except wall time |
| Fuzz 1 000 seeds, `--large` (new) | **0 failures**; 666 seeds on `arena:large_v1`, 552 699 ticks, 95 199 events |
| UI flow | PASS, 30 checks |
| `large_map_report.gd` | two runs byte-identical |

New tests (`tests/integration/arena_large_map_test.gd`, 12):
- dimensions, checksum and item counts, plus catalog and verifier resolution;
- deterministic loading and mirror symmetry;
- spawn positions per slot, also as placed by the simulation;
- spawn separation and exit distance;
- reachability of every item and connectivity from every spawn;
- ghost house box, gate rules and that all 4 ghosts leave in a real match;
- tunnels: both rows, both directions, by `Movement` and by an input-driven pac in the simulation;
- power orbs;
- fairness: the 12-step rule, quadrants and nearest-spawn territory;
- no dead ends, no open 2 × 2 blocks, junction gap;
- bonus tile;
- existing maps unchanged.

### Tile scale (design §2.1, §2.4)
Measured in the real `GameScreen` layout (headless, no safe-area insets).
The reference cell is Classic's `fit()` result; the Large map would be drawn at the
same cell. Camera follow is 3.4b, so these figures are computed, not rendered.

| Profile | Play area (canvas) | Cell (canvas) | Tile (physical px) | Large map (canvas) | Visible tiles | Camera axes | Look-ahead (tiles) |
|---|---|---|---|---|---|---|---|
| Xiaomi portrait, D-pad | 704 × 1108 | 33 | 55.92 | 957 × 1221 | 21.33 × 33.58 | x/y | 10.17 × 16.29 |
| Xiaomi portrait, swipe | 704 × 1462 | 33 | 55.92 | 957 × 1221 | 21.33 × 37.0 | x | 10.17 × 18.0 |
| Xiaomi landscape, D-pad | 2215 × 1264 | 52 | 49.56* | 1508 × 1924 | 29.0 × 24.31 | y | 14.0 × 11.65 |
| Xiaomi landscape, swipe | 2577 × 1264 | 52 | 49.56* | 1508 × 1924 | 29.0 × 24.31 | y | 14.0 × 11.65 |
| 720×1600 portrait, D-pad | 704 × 1108 | 33 | 33.00 | 957 × 1221 | 21.33 × 33.58 | x/y | 10.17 × 16.29 |
| 720×1600 portrait, swipe | 704 × 1462 | 33 | 33.00 | 957 × 1221 | 21.33 × 37.0 | x | 10.17 × 18.0 |
| 720×1600 landscape, D-pad | 2214 × 1264 | 52 | 29.25 | 1508 × 1924 | 29.0 × 24.31 | y | 14.0 × 11.65 |
| 720×1600 landscape, swipe | 2576 × 1264 | 52 | 29.25 | 1508 × 1924 | 29.0 × 24.31 | y | 14.0 × 11.65 |

\* Exactly 52 × (1220 ÷ 1280) = **49.5625 px**. `results/phase3/large_map.json`
records 49.57 because the tool divides by the rounded canvas width (2 845);
the file is left as generated.

- Shrink-to-fit, which the design rejects, would give a 24-unit cell in portrait (24 px on 720 × 1600, 41 px on the Xiaomi).
- Look-ahead is ≥ 8 tiles on every followed axis (except at clamped map edges).
- **Tile size rule:** met in portrait on both phones (55.9 px ≥ 50 on the Xiaomi, 33 px ≥ 29 on 720 × 1600) and on 720 × 1600 landscape (29.25 ≥ 29).
- **Accepted measurement, Xiaomi landscape: 49.5625 px** against the nominal ≥ 50 px. **Accepted by the project owner at the 3.2 review; not a blocking defect.**
  - It is exactly Classic's existing tile on the same screen and orientation, which is what D4 requires ("same tile scale as Classic").
  - The design's 50 px came from an estimated 52.7-unit cell; the real layout rounds down to a whole 52 units.
  - The approved 27 × 33 fallback would not improve it: the tile comes from Classic's 21 × 24 layout in the play area, not from the Large map's size. The fallback was therefore not triggered, and `arena:large_v1b` was not created.
  - The project's compatibility goal is a broad range of Android phones, screen sizes, resolutions and aspect ratios, not tuning for one device. The Xiaomi and 720 × 1600 profiles are reference measurements within that goal.
- The other readability rows of §2.4 cannot be judged in 3.2 without the camera, HUD and minimap (3.4b/3.5) and a device build (needs your approval):
  - pellets, orbs and fruit at arm's length;
  - colour separation;
  - overlap of HUD, leaderboard, minimap and D-pad.

### Clear-time measurement (input for design §5)
10 seeds per cell. Every slot is driven by the shipped game bots
(`SimpleBot.with_skill`) at the match difficulty. Mode 2 on `arena:large_v1`,
compared with the Small Arena (mode 1, `test:arena_8p`). Seconds are min / median / max.

| Players, difficulty | Large: cleared | Large: seconds | Small: cleared | Small: seconds |
|---|---|---|---|---|
| 2 pacs, easy | 10/10 | 30.5 / 33.7 / 39.2 | 10/10 | 14.6 / 16.9 / 21.9 |
| 2 pacs, normal | 10/10 | 30.5 / 33.7 / 39.1 | 10/10 | 13.0 / 18.4 / 33.9 |
| 2 pacs, hard | 10/10 | 41.9 / 45.6 / 60.9 | 10/10 | 15.2 / 24.7 / 29.1 |
| 4 pacs, easy | 10/10 | 16.1 / 21.1 / 25.1 | 10/10 | 7.8 / 9.4 / 11.4 |
| 4 pacs, normal | 10/10 | 15.6 / 19.1 / 21.8 | 10/10 | 7.8 / 10.1 / 12.0 |
| 4 pacs, hard | 10/10 | 21.0 / 23.4 / 32.8 | 10/10 | 12.9 / 13.2 / 19.8 |
| 8 pacs, easy | 10/10 | 11.3 / 12.2 / 15.3 | 10/10 | 5.5 / 6.4 / 7.2 |
| 8 pacs, normal | 10/10 | 11.7 / 12.3 / 13.4 | 10/10 | 5.2 / 6.7 / 7.2 |
| 8 pacs, hard | 10/10 | 12.1 / 14.3 / 17.6 | 10/10 | 5.7 / 6.0 / 6.0 |

- Every Large match empties the maze. Medians are about 12 s with 8 players, 19–23 s with 4, and 34–46 s with 2.
- That is faster than the design's estimate (about 20 s with 8 players, 45–60 s with 2), because the map has 408 items rather than the estimated 450–550.
- So with the Phase 3 rules (no respawn), most of a 180 s match on this map is played on an empty maze.

### Changed files
- Added:
  - `src/levelgen/arena_mazes.gd`;
  - `tests/integration/arena_large_map_test.gd`;
  - `tools/phase3/large_map_report.gd`;
  - `results/phase3/large_map.json`, `results/phase3/fuzz_1000_seeds_3_2_large.json`;
  - Godot `.uid` files.
- Modified:
  - `src/levelgen/level_catalog.gd`: `ARENA_LARGE`; `arena:*` refs resolve through `ArenaMazes`.
  - `src/diagnostics/determinism_suite.gd`: 4 scenarios added; levels resolve through `LevelCatalog`.
  - `src/diagnostics/invariant_fuzz.gd`, `tools/fuzz/run_fuzz.gd`, `tools/fuzz/run_parallel.py`: `--large` option.
  - `tests/determinism/golden/sim_v3.json`: additions only.
  - `docs/phase3-report.md`, `docs/08-roadmap.md`.
- Not modified: `sim_v2.json`, the five 3.1 v3 entries, `test_mazes.gd`, `classic_mazes.gd`, the simulation core (`src/core`), GhostBrain, bots, UI, view, session, backend.

### Deviations and limitations
1. **Xiaomi landscape tile 49.5625 px vs the nominal 50 px: accepted** at the 3.2 review as a measurement, not a defect. It equals Classic's tile, and the fallback would not change it.
2. **Readability review incomplete.** Only the tile-size and look-ahead rows are measured. The visual rows need the camera, HUD and minimap (3.4b/3.5) and a device run (needs approval). Measurements are headless and ignore device safe-area insets.
3. **ASCII review: done and approved.** The layout above, checksum `760855754e93546c`, is frozen. It was cross-checked by an independent rebuild of the committed source and by the map tests.
4. **Item count 408**, below the design's 450–550 estimate (an estimate, not a rule), so clear times are shorter (above).
5. **Spawns chosen by search** over the layout rules plus the extra territory balance check (documented above). The first candidate set was replaced before anything was committed.
6. Bots on the new map are unchanged (3.3 adds roaming and the stuck scans). The clear-time runs and golden scenarios show every bot collecting items, but no stuck scan was run in 3.2.
7. 32-bit ARM not tested; ARM64 only under qemu. CI still blocked by billing.

### Reproduce
```
godot --headless -s tests/run_tests.gd -- arena_large_map
godot --headless -s tools/determinism/run_suite.gd -- /tmp/v3.json --v3     # == golden/sim_v3.json
godot --headless -s tools/phase3/large_map_report.gd -- --out=/tmp/lm.json  # == results/phase3/large_map.json
GODOT=godot python3 tools/fuzz/run_parallel.py --seeds 1000 --jobs 4 --large --out /tmp/fl
```

## 3.3 Large Arena AI roaming

Authorized after the 3.2 closure. Scope: game bots (`SimpleBot` with
`stable_nav`) on `arena:large_v1` in mode 2: item and power-orb seeking,
roaming once the maze is empty, ghost avoidance, the three difficulties,
Hard rival hunting while powered, stuck scans (design §3.5, §7.2 step 3.3).
Not in scope and not changed: GhostBrain, the map and its checksum, the
simulation rules, scoring, match length, respawn, camera follow, minimap,
HUD, session wiring (3.4), backend.

### What changed (`src/ai/bots/simple_bot.gd`, mode 2 and `stable_nav` only)
- **Roaming.** When `items_left == 0` (the maze never refills in mode 2), the
  bot goes for the bonus fruit while it is up; otherwise it walks to a random
  reachable tile at least `ROAM_MIN_DIST` = 12 steps away, with its normal
  ghost avoidance, then picks the next. A target not reached within
  `ROAM_TICKS` = 300 (10 s) is replaced.
- **Cut-off targets.** If the roam target (or the fruit) is inside a ghost's
  danger zone and no safe path exists, the bot picks a new roam tile at once
  (up to `ROAM_RETRIES` = 3 per decision) instead of using the escape
  direction. Found by the 30-minute scan: in a corridor, the escape direction
  alternated between the two tiles ahead and the pac reversed every tick on
  one spot until the stuck recovery fired (1 recovery in `large_1v7_hard`,
  seed 4, tick 1 339). After the fix: 0.
- **Arrival.** A roam target counts as reached when the pac's tile equals it,
  not only at `prog == 0`; a pac passes a centre within a tick, and waiting
  for the exact centre made bots shuttle onto the tile (seen during
  development: 29–31 detections per 1 + 7 config before the fix, 0 after).
- **Hard rival hunting.** A powered Hard bot (more than 45 ticks of power
  left) also targets rivals it can eat (alive, unpowered, unshielded),
  besides frightened ghosts. **Discrepancy with the design:** §3.5 says
  "Hard bots still hunt rivals while powered (unchanged)", but the pre-3.3
  code hunted only frightened ghosts. 3.3 implements the behaviour the
  design describes, in mode 2 only; modes 0 and 1 keep the old targeting.
  Flagged for review.
- Stuck detection, recovery and their thresholds are unchanged. Modes 0 and
  1 never enter the new paths; `SimpleBot.new()` (the golden reference bot,
  `stable_nav` off) is unchanged.

### Changed files
- Added:
  - `src/ai/roam_meter.gd`: distinct tiles per pac per 10 s window on an empty maze;
  - `tests/integration/large_arena_ai_test.gd` (12 tests);
  - `tools/phase3/large_ai_report.gd` → `results/phase3/large_ai.json`;
  - `tools/phase3/large_ai_demo.gd` (recording harness, below);
  - `results/phase3/stuck_scan_large_30min.json`;
  - `results/phase3/media_3_3/` (2 videos, 6 screenshots, `.gdignore`);
  - Godot `.uid` files.
- Modified:
  - `src/ai/bots/simple_bot.gd` (above);
  - `tools/ai/stuck_scan.gd`: `large_configs()` (9 configs, kept apart from `configs()`, so the Phase 2 list and `npc_navigation_test` are unchanged), `--only=PREFIX`, roaming coverage in the output;
  - `docs/phase3-report.md`, `docs/08-roadmap.md`.
- Not modified: GhostBrain, `src/core`, `src/levelgen` (map and checksum `760855754e93546c`), `sim_v2.json`, `sim_v3.json`, `npc_navigation_test.gd`, UI, view, session, `export_presets.cfg`, backend.

### Results (x86_64, Godot 4.7.2 headless; all on the final code)
| Check (design §7.2, 3.3) | Result |
|---|---|
| Test suite | **138 passed, 0 failed** (126 existing + 12 new) |
| Stuck scan, 9 `large_*` configs × 30 min (1 + {1, 3, 7} bots × 3 difficulties) | **0** frozen / circling / housed episodes; **0** recoveries needed |
| Roaming after the maze is empty (same scan) | min **36** distinct tiles per bot per 10 s (accept ≥ 20); per config 36–47 |
| Existing `npc_navigation_test` and old-maze scans | unchanged file, all pass (18 configs, 0 episodes, 0 recoveries) |
| Full 1 + 7 matches, 10 per difficulty | all 30: 5 400 ticks, `END_TIME`, every bot scores > 0, replay verifies, 408 items collected, 0 nav episodes, 0 stuck detections |
| Difficulty ordering, 200 matches 1 Hard vs 1 Easy | Hard first in **142 (71.0 %)**, Easy first 58, ties 0 (accept ≥ 60 %) |
| `sim_v2.json`, `sim_v3.json` regenerated | byte-identical (the reference bot is unaffected) |
| ARM64 (qemu user-mode) | v2 and v3 goldens equal the committed files except the `arch` field; one full 1 + 7 match per difficulty identical to x86 (final hashes `f1a778ee999caf58`, `b8e441c7ec5c6200`, `6afd31c3fe9f95fd`) |
| Fuzz, 1 000 seeds: default, `--timed`, `--timed --large` | 0 failures; identical to the 3.1 / 3.2 result files except wall time (the fuzz drives its own inputs, not game bots) |
| UI flow | PASS, 30 checks |

Full-match statistics (`results/phase3/large_ai.json`, 10 matches each):

| Difficulty | Maze empty after (s, min / median / max) | Rivals eaten | Deaths | Min roam tiles / 10 s | Roam targets reached |
|---|---|---|---|---|---|
| Easy | 10.4 / 11.8 / 13.6 | 64 | 463 | 35 | 3 653 |
| Normal | 11.9 / 12.5 / 14.9 | 68 | 183 | 39 | 3 802 |
| Hard | 12.9 / 17.0 / 20.0 | 124 | 186 | 41 | 3 387 |

With 8 bots the maze empties in 10–20 s of the 180 s match; the rest is
roaming, fruit and fights (risk R1, input for §5).

New tests (`large_arena_ai_test.gd`):
- full 1 + 7 match per difficulty;
- items sought before any roaming;
- roaming on an empty maze, 3 difficulties × {2, 4, 8} pacs;
- roam target distance;
- fruit sought on an empty maze;
- both tunnels (rows 10 and 26) in both directions;
- starts from every junction and corner (more than 100 spots);
- ghost avoidance while roaming (fewer deaths than with avoidance off);
- Hard hunts rivals only while powered (and only in mode 2);
- Hard eats rivals in real matches;
- no roaming outside mode 2;
- bot matches are deterministic.

### Visual sample (real game, recorded)
Recorded from the real `GameScreen` (`scenes/game.tscn`, shipped simulation,
bots and renderer) with Godot's movie maker at a fixed 30 fps, 1080 × 2400,
under Xvfb (software OpenGL), encoded to H.264 540 × 1200:
- `results/phase3/media_3_3/large_ai_collect.mp4`, 25 s: match start, 8 bots
  collecting; the maze empties within the clip and the bots switch to roaming.
- `results/phase3/media_3_3/large_ai_roam.mp4`, 25 s: from 1:30 of match
  time, all 8 bots roaming the empty maze.
- `results/phase3/media_3_3/01`–`06_*.png`: screenshots from both clips.

Demo limitations:
- AI only: the player slot runs on autopilot.
- Today's fit-to-screen view: camera follow is 3.4b.
- The HUD is hidden, because its TIME field supports mode 1 only until 3.4. A caption overlay drawn by the demo harness shows match time, items left and each bot's state.
- Not a device recording.

### Android APK
`build/android/pacman-arena-phase3.3-debug.apk` was exported from this code
with the existing "Android" preset (debug, armeabi-v7a and arm64-v8a). It is
not committed (`/build/` is ignored); it was delivered to the reviewer
separately.

**Limitation:** the menu still starts only Classic (mode 0) and Small Arena
(mode 1). The 3.3 changes run only in mode 2 on the Large map, which becomes
selectable in 3.4/3.5. Played from the menu, this APK therefore behaves like
3.2; the recordings above show the 3.3 behaviour. Not installed or run on a
device.

### Limitations
1. Hard rival hunting: see the design discrepancy above (flagged for review).
2. Ghost avoidance is unchanged. Easy (radius 1, 25 % mistakes) dies about 2.5 × as often as Normal or Hard; this is the existing difficulty design.
3. The stuck-scan JSON contains wall time, so it is not byte-reproducible; the counts are.
4. 32-bit ARM not tested; ARM64 only under qemu. No device run. CI still blocked by billing.

### Reproduce
```
godot --headless -s tests/run_tests.gd -- large_arena_ai
godot --headless -s tools/ai/stuck_scan.gd -- --minutes=30 --only=large_ --out=/tmp/scan.json
godot --headless -s tools/phase3/large_ai_report.gd -- --out=/tmp/ai.json     # == results/phase3/large_ai.json
xvfb-run -a -s "-screen 0 1080x2400x24" godot --rendering-driver opengl3 --write-movie /tmp/collect.avi \
  --fixed-fps 30 -s tools/phase3/large_ai_demo.gd -- --part=collect --seconds=25 --shots=/tmp/shots
#   (window size 1080 × 2400 via a temporary override.cfg; --part=roam --at=90 for the roaming clip)
```

**3.3 review:** accepted and closed. Hard rival hunting approved as
implemented: only while powered, only in Large Arena (mode 2).

## 3.4 Match session, timer and leaderboard

Scope: the Large Arena session lifecycle and result data, plus the in-game
timer and live leaderboard (design §6.2, §7.2 step 3.4). Not in scope: the
camera and minimap (3.4b), and the setup and results screens (3.5). The
simulation (`src/core`), the map, the rules and the replay format are unchanged.

### What changed
- `GameSetup.arena_large(difficulty, bots)`: mode 2 on `arena:large_v1`. `arena()` is unchanged.
- `GameSession` (`src/game/game_session.gd`):
  - **Exactly-once end.** `match_ended(result)` is emitted once per match, after the replay is saved. `_game_over()` is guarded, and `step_once()` does nothing once the match has ended, so the final replay takes no extra input frame.
  - **Result snapshot.** `result: MatchResult` keeps the final snapshot; `restart()` clears it.
  - **Timer.** `seconds_left()` in mode 2 is rounded up: 3:00 during READY and at the start, 0:00 only at the end. Only ticks count, so READY, pause and the background (which pauses) don't. Small Arena still rounds down; Classic returns -1.
  - **Rank and standings.** `human_rank()` in mode 2 uses `ranks()` (shared ranks). `standings()` gives live rows (slot, rank, score, items) in display order.
- `MatchResult` (`src/game/match_result.gd`, new): plain-value snapshot of mode, map, difficulty, seed, sim version, ticks, end reason, replay path, and one row per participant (rank, score, items, deaths, ghosts, rivals, fruit). It is built from the mode's `ranks()` and `placements()`. Deaths are statistics only. It is independent of later state changes.
- In-game UI (mode 2 only):
  - **HUD:** TIME rounded up; gold with a once-per-second pulse in the last 10 s; RANK shows shared ranks as "2=".
  - **Leaderboard** (`src/ui/leaderboard.gd`, new): top 3 plus you, shared ranks shown as "2=". It is display-only, rebuilds at most 4 times per second and only on change. Placed top-left of the play area in portrait, in the HUD column in landscape.
  - **Sounds and banners:** a tick sound in each of the last 10 s (respects the sound setting). READY shows "3:00". At the end, a "TIME!" banner for 1.5 s, then the existing match-over panel, now fed from the snapshot (shared ranks, items, your ghosts / rivals / deaths). The full results screen is 3.5.
- Classic and Small Arena paths are unchanged.
- The performance test gains a `large_1v7` frame-rate run. Existing runs keep their seeds.
- The `arena_map` setting in the design's file table is left for 3.5, where the setup screen uses it.

### Results (x86_64, Godot 4.7.2 headless)
| Check | Result |
|---|---|
| `large_session_test.gd` (new, 8 tests) | all pass. Covers: setup; timer 3:00 → 0:00 and frozen in READY / pause; full match with jittery frames (exactly 5 400 ticks, `END_TIME`, maze empties mid-match with no early end and no respawn); `match_ended` and GAME_OVER once; result, replay and tick unchanged by later frames, steps, pause and restart; replay verifies; ranking 1, 2, 2, 4 with deaths ignored; standings equal `ranks()` on every tick; leaderboard ≤ 4 updates/s; identical hashes at 60 / 30 / 144-90 Hz and with jittery frames; Small Arena and Classic unchanged |
| Focused regression | `game_session` 12, `arena_timed` 7, `version_compat` 7 (Classic and Small Arena equal the 3.0 baseline), `golden` 4, `replay` 14, `ticket` 6, `level_catalog` 4: all pass |
| UI flow | PASS, 38 checks (30 existing + 8 Large: timer, leaderboard, last-10-s gold, end at 5 400, `match_ended` once, TIME! banner, then the panel; Small Arena has no leaderboard) |
| Perf test, build host (Xvfb, llvmpipe, 720 × 1280) | PASS. `large_1v7`: 60.0 fps average, frame p99 16.67 ms, max 19.9 ms, 0 % of frames over 25 ms, sim step 0.23 ms average. Existing `classic_solo` and `arena_1v7` runs still at 60.0 fps; both input runs pass. The device run is 3.7 |

### Limitations
- The leaderboard sits over the top-left of the maze until the camera (3.4b) moves the play area under the overlays.
- No device run. 3.3 scans not repeated, since bots are unchanged. CI is still blocked by billing.

## 3.4b Camera follow and minimap

Scope: design §2.1, §6.4–§6.6, §7.2 step 3.4b. These are presentation-only changes. The simulation, session input, replays and the Classic / Small Arena paths are unchanged. Not started: 3.5 (setup and results screens).

### What changed
- **`ViewCamera`** (`src/view/view_camera.gd`, new; pure math):
  - Each axis follows only when the map overflows the play area on that axis.
  - Smoothing: τ = 0.12 s.
  - Clamp after every update, and pixel-snapped offsets kept on whole physical pixels inside the map.
  - Tunnel wrap: a target jump of more than half the map triggers a 0.15 s ease to the opposite clamped edge.
- **`GameView`:**
  - All map layers now sit in one `world` node. `fit()` (Classic, Small Arena) leaves it at (0, 0), as before.
  - `setup_camera()` (Large only):
    - the reference cell is Classic's 21 × 24 `fit()` cell;
    - the play area is `min(map, available)` per axis;
    - the target is the human's interpolated draw position, the same value the actors layer draws.
  - Camera behaviour:
    - snaps on the first frame, during READY, on resize or rotation, and on resume;
    - frozen while paused;
    - holds while the human is dead;
    - on respawn, eases, or cuts after a 0.2 s fade when the spawn is more than a screen away.
- **`Minimap`** (`src/ui/minimap.gd`, new):
  - Content: a static map texture built once per level, alive pacs as slot-coloured dots (you larger, with a gold ring, drawn last), and the camera frame. Ghosts, pellets and the fruit are not shown.
  - Fades to 30 % in 0.2 s when you, or a ghost within 3 tiles of you, is under it.
  - Display-only (`mouse_filter = IGNORE`).
  - Tile size is at least 4 canvas units and 4 physical px.
  - Placement: top-right of the play area in portrait; in the HUD column under the leaderboard in landscape.
  - Shown only while the camera follows.
- **`SwipeInput`:** swipes that start inside the minimap or leaderboard rectangles are discarded (`exclude`). The D-pad doesn't overlap either.
- **`PerfProbe`:** camera metrics for the Large run (frames outside the map, step σ, lag).
- **New tools:**
  - `tools/ui/large_view_flow.gd`: the real `GameScreen` at fixed 60 fps.
  - `tools/phase3/classic_small_capture.gd`: deterministic Classic and Small Arena captures.

### Deviations and decisions (routine, within the design)
1. **Tunnel wrap ease curve.** After a wrap the pac re-enters half outside the far edge. "Visible within 1 frame" therefore needs that edge on screen by the next frame. A smoothstep ease left the pac off-screen for 5 frames. The ease is now front-loaded: ease-out with exponent 12, so 95 % of the travel happens in the first 2/9 of the time. It still settles within 0.15 s, with no long pan.
2. **"No overflow" case.** At Classic's reference cell the 29 × 37 map always overflows on Classic's limiting axis. A fixed camera on both axes therefore can't happen with this map, so it is tested in `ViewCamera` alone.
3. **Minimap wall colour** `26458c` (was `2b4c9a` in the first draft). This gives every slot colour at least 3:1 contrast (minimum 3.34, slot 3); the draft gave 2.97.
4. **"Screenshots identical to the 0.2.2 shots".** The 3.0 report showed that free-running captures aren't pixel-reproducible: animations follow wall-clock time and the particle RNG is cosmetic and unseeded. The check is done instead with a deterministic capture: `--fixed-fps 60`, particle RNGs seeded by the tool only. The same captures from the code before 3.4b (`9ce303d`, via a git worktree) and after are compared pixel for pixel. Since 3.0 showed Classic and Small Arena unchanged since 0.2.2 by hashes and replays, this checks the same thing exactly.

### Results (x86_64, Godot 4.7.2; headless unless noted)
| Check (design §7.2, 3.4b) | Result |
|---|---|
| `view_camera_test.gd` (new, 7) | all pass. Covers: axes per layout (portrait with D-pad: x and y; swipe-only; landscape: y only, x narrowed to the map); clamp for 400+ random targets and every corner and edge at both screens and orientations (scales 1.0 and 1.694; 0 frames outside, offsets on whole physical px); a 40 s real match with 0 frames outside and the pac within 1.5 tiles of the centre in straight runs; smoothness on a straight run at 60 / 90 / 120 / 144 Hz and jittery frames (step σ ≤ 0.5, no step against the motion); both tunnels both ways (0 frames outside, opposite edge within 0.15 s + 1 frame, pac visible within 1 frame); death hold and respawn within 0.4 s (near: ease; far: cut after fade); pause freeze, resume snap, READY on the spawn |
| `presentation_boundary_test.gd` (new, 2) | identical hash on all 1 200 ticks with no view vs camera at 704 × 1108 (scale 1.0 and 1.694), landscape and swipe-only (minimap updated too); replays recorded with the camera verify; source check passes for `view_camera.gd`, `minimap.gd` and the `GameView` camera section (no `rng`, step, input push, `advance`, state writes or replay access) |
| `large_view_flow.gd`, headless and Xvfb, `--fixed-fps 60` | **PASS, 126 checks.** Covers: four-edge drive by scripted input to all 4 edges and 4 corners in portrait with D-pad, swipe-only and landscape (camera inside the map and pac fully inside the play area on every frame; corner screenshots); minimap on every frame of a full 1 + 7 match (dots on pac tiles, dead pacs hidden, frame = visible rectangle); readability at 720 × 1600, scale 1.0 (4 px per tile, dots 10 / 14 px, contrast ≥ 3:1 for all 8 colours against walls and corridors, no overlap with HUD, leaderboard or D-pad, fades to 30 % under the human); inertness (taps and 4 swipe directions on minimap and leaderboard: no direction, no input applied, touch discarded, no ripple, camera unchanged, 0 mouse clicks; control swipe on the maze is applied); Classic and Small Arena have no camera, minimap, leaderboard or swipe exclusion, and the world sits at (0, 0) |
| Classic and Small Arena unchanged (deterministic capture, before vs after 3.4b) | **18 of 18 screenshots pixel-identical**: Classic solo, Classic 3 rivals and Small Arena 1 + 7, each at 720 × 1600, 1600 × 720 and 720 × 1280, at READY and in play. View position, size, cell and state hash identical |
| Focused regression | `large_session` 8, `game_session` 12, `version_compat` 7, `golden` 4, `replay` 14: all pass. UI flow PASS, 38 checks |
| Perf (`perf_test.tscn`, Xvfb llvmpipe, 720×1280) | large_1v7 (camera, minimap, leaderboard): 59.9 fps, frame p95/p99 16.67 ms, 0.11 % > 25 ms, max 73.1 ms (one hitch; the previous run max was 29.1 ms). Camera: 2 696 frames, 0 outside the map, lag p50 0.0 / p95 1.19 tiles. Small Arena 1v7 60.0 fps, Classic 60.0 fps; input checks pass (swipe to tick ≤ 16.3 ms). CPU p50 per frame: large 18.6 ms vs small arena 13.8 ms. Large costs about a third more CPU on this software renderer, but frame pacing is unchanged |

Media: `results/phase3/media_3_4b/`. Portrait screenshots: D-pad top-left and bottom-right corners, and swipe-only top-right. Landscape screenshots: top-left and bottom-right. Also a minimap close-up at 720 × 1600.

Limitations:
- No real device run. Device frame time, readability and touch feel are deferred to 3.7.
- The extra CPU cost of the Large Arena is measured only on a software renderer.
- In portrait the leaderboard sits over the maze (per design §6.2) and fades out of the way only with the minimap rule.
- CI is still blocked by billing; all results above are local runs.

## 3.5 Large Arena setup and results UI

Scope: design §6.1–§6.3, §7.2 step 3.5. These are UI changes only. Simulation, rules, scoring, duration, AI, map, camera and minimap are unchanged.

### What changed
- **Arena setup** (`main_menu.gd`, main menu → "Arena vs AI"):
  - **Map:** *Large - 3:00* (mode 2, default) or *Small - classic* (the 0.2.2 Arena: mode 1, `test:arena_8p`).
  - **Difficulty:** Easy, Normal or Hard.
  - **AI opponents:** 1–7, for up to 8 players. A line shows the player count ("8 players: you + 7 AI").
  - **Rule summary:** follows the chosen map.
  - **Saving:** the choices persist in `settings.cfg` (`GameSettings.arena_map`, new, default Large, also for upgraded installs).
  - **Start:** builds the setup through `GameSettings.arena_setup()`.
  - **Keys and D-pad:** Start has focus, and the arrow keys or D-pad reach every option.
- **In-game HUD, Large only:** `ITEMS n` (your items collected, the tie-break) in the lives row. Portrait: under the score. Landscape: above the leaderboard. Timer, RANK "n=" and the live leaderboard are as approved in 3.4.
- **Results** (`results_table.gd`, new; `GameScreen._show_large_results`), built only from the `MatchResult` snapshot:
  - "You placed 2nd= of 8".
  - A table of every player in rank order: rank (shared ranks "n=", the next rank skipped), slot colour and name, score, items. Your row is gold.
  - Your stats line (ghosts, rivals, deaths), with a note that stats don't count for rank.
  - "Normal - Large - 3:00 - Replay saved".
  - **Play again** (same choices, new seed) and **Main menu**. Back also returns to the main menu.
  - `Overlay.show_menu` accepts an optional content control. Classic and Small results still use the same lines.
- **Tools:**
  - `tools/phase3/large_flow_capture.gd` (new): media of the full flow.
  - `classic_small_capture.gd` now also captures the game-over and results panel (`--over`).

### Results (x86_64, Godot 4.7.2)
| Check (design §7.2, 3.5) | Result |
|---|---|
| UI flow (`tools/ui/ui_flow.gd`), headless and Xvfb | **PASS, 66 checks (28 new).** Setup: map, difficulty and AI chosen by touch and by D-pad / keys; player and rule text follow the choices; choices saved in `settings.cfg` and shown again; Back. Start gives Large, Normal, 1 + 7 (mode, map, AI count, 8 pacs). Results after a real 1 + 7 match: 8 rows equal the snapshot (rank text, score, items, you). Play again starts a new Large match (new seed, 3:00). A constructed tie snapshot renders 1, 2=, 2=, 4, 5, 6=, 6=, 8 and "You placed 2nd= of 8". Main menu and Back return to the menu. Small from the menu is mode 1 on `test:arena_8p`, with no leaderboard, minimap, camera or ITEMS and the 0.2.2 results panel |
| Classic and Small unchanged (deterministic capture, `--fixed-fps 60`, 3.4b code `04ebceb` vs 3.5) | **27 of 27 screenshots pixel-identical** (Classic solo, Classic 3 rivals, Small 1 + 7 at 720 × 1600, 1600 × 720 and 720 × 1280; READY, play, game over / results panel). Layout JSON identical. The 0.2.2 reference is chained through 3.4b (same method as 3.4b) |
| `arena_setup_test.gd` (new, 2) | pass. All 7 × 3 choices map to the right setup (Large: mode 2, large map, 5 400 ticks, 1 + n pacs; Small: the 0.2.2 Arena); results table tie and skip rendering |
| Large view flow (rerun because the HUD changed) | PASS, 126 checks (no overlap of the HUD, leaderboard, minimap and D-pad) |
| Focused regression | `game_session` 12, `large_session` 8, `view_input` 9: all pass |

Media (`results/phase3/media_3_5/`, real scenes and a real 1 + 7 match, seed 3505, human on autopilot, 720 × 1600 and 1600 × 720): main menu, Small and Large setup, READY, gameplay at 1:59, last seconds (gold timer), TIME!, results. Both orientations give the same result, as expected from determinism.

Observation, by design: with 8 players the Large maze is empty after about 30 s (as measured in 3.2). Without respawn (D3), scores after that change only through ghosts and rivals. Item respawn stays a separately approved extension (design §5).

### Android APK
`build/android/pacman-arena-phase3.5-debug.apk`:
- debug, armeabi-v7a and arm64-v8a, existing "Android" preset;
- signature verified with `apksigner`;
- SHA-256 `f63708ed038ae25eec647908f923105e4ad69ccfbaaa9a76bc398e8c544c3e7a`.

It is not committed (`/build/` is ignored). Large Arena is now playable from the menu. It has not been installed or run on a device (3.7).

### Limitations
- No device run (3.7).
- The tie screenshot uses a constructed snapshot; real matches seldom tie on both score and items. Ranking ties are covered by the 3.4 tests.
- CI is still blocked by billing.

## 3.6 Server and backend sync (no deploy)

Scope: design §4.6, §7.2 step 3.6. Backend commit `3a0ca02` on `pacman-backend` (same branch). Nothing deployed: the VPS is unchanged.

### What changed
- **Backend `matchcfg`:**
  - `CurrentSimVersion = 3`, `ModeArenaTimed = 2`.
  - `ModesFor` / `Check` / `Validate` mirror the client's `SimVersion.modes_for()` / `check()`: v2 has modes 0–1; v3 has modes 0–2; v1, v4+, unknown modes and (v2, mode 2) are rejected; player count 1–8.
  - `Parse` validates.
  - The matchmaker still creates mode 1 tickets (now version 3) and validates the config before allocating.
- **Interop fixtures (both directions, `pacman-backend/testdata`, copied to `tests/fixtures`):**
  - v3 tickets for mode 1 and mode 2;
  - the v2 fixtures kept (`*_v2.txt`);
  - a Go-signed (v2, mode 2) ticket for rejection.
  - `tools/write_interop_fixture.gd` now writes the two v3 GDScript tickets.
  - The Go test fails if the Go fixtures are out of date.
- **Arena Server (client repo):**
  - `MatchHost.level_for()`: mode 2 tickets play `arena:large_v1` (ruleset 5 400 ticks from the mode); modes 0 and 1 are unchanged (`level_factory`).
  - A ticket whose player count exceeds the map's spawns is rejected ("config").
  - `ServerMatch.result()`: final standings in display order with the mode's `ranks()` (the offline results ranking).
  - The wire format and `PROTOCOL_VERSION` are unchanged.

### Interpretation (flagged)
§7.2 says "the v2 fixture is rejected by the new client". That fixture is a (v2, mode 1) ticket. The approved §4.2 table, implemented in 3.1, accepts v2 for modes 0 and 1 (same rules). I kept §4.2:
- The kept v2 fixture is tested as accepted.
- The rejection test uses a Go-signed (v2, mode 2) ticket (`mode_not_in_version`).

If v2 tickets should be refused outright online, that is a one-line change to `SUPPORTED` for tickets only. Please confirm.

### Results
| Check (design §7.2, 3.6) | Result |
|---|---|
| Go `matchcfg` (`go test ./...`, `go vet`) | pass. v3 round-trip for modes 0–2; the 13-case version/mode table (same as the client); (v2, mode 2) rejected; unknown modes 3 and 255 rejected; player count 0, 9 and 255 rejected |
| Interop fixtures | Go verifies the GDScript v3 mode 1, v3 mode 2 and v2 tickets and parses their configs. GDScript (`ticket_test`) verifies the Go v3 mode 1 and mode 2 tickets (mode 2 ruleset 5 400) and the v2 mode 1 ticket (§4.2), and rejects (v2, mode 2) |
| Headless server match, mode 2, 8 bots (`server_test`) | 5 400 ticks, `END_TIME`; `result()` ordered by `ranks()` (score, then items); items collected + left = map total; the same seed gives the same hash and result |
| Server version rules (`server_test`) | a mode 2 ticket creates a Large match (29 × 37, 8 pacs); mode 1 is unchanged; (v2, mode 2), unknown mode, v4 and 9 players are rejected |
| Fleet (`fleet_test`) | a v2 server is never allocated for a v3 match (even when it is the only one with capacity); a v3 server is used once registered; v2 matches still go to the v2 server |
| Focused regression | `ticket_test` 3, `version_compat` 7, `server_test` 9 (3 new): pass. Go: `fleet`, `matchcfg`, `tickets`: pass |

Note: the existing "ObjectDB instances leaked at exit" warning of the test runner also appears without the 3.6 changes (same counts) and does not fail any test.

### Limitations
- No live Nakama or Arena Server process run; the server tests use the in-memory transport.
- No deploy.
- CI is blocked by billing.

## 3.7 Verification, device run and Phase 3 closure

### Real-device validation (manual)
- **Method:** the user installed the Phase 3.5 APK (SHA-256 `f63708ed038ae25eec647908f923105e4ad69ccfbaaa9a76bc398e8c544c3e7a`) on their Android phone. They played through the manual checklist: lifecycle, Classic and Small Arena regression, Large Arena with several AI counts and all difficulties, timer and results, camera, tunnels, minimap, portrait and landscape, touch and D-pad, pause, resume and backgrounding.
- **Result:** reported as **passed**: "everything worked correctly, with no visible issues". No defects were reported, so nothing was fixed.

**Not measured or not run** (nothing is assumed for these):
- Device model, Android version and screen resolution were not reported.
- The scripted adb tests were not run (`run_device_tests.sh`: on-device golden tests, replays, fuzz; `run_perf_test.sh`: frame times).
- FPS and frame pacing, memory, temperature, battery, and the stopwatch timing of a 180 s match were not measured.
- The 20–30 min stability run has no recorded duration.

The on-device criteria of design §7.2 (step 3.7) therefore rest only on the manual confirmation, not on recorded measurements:
- ≥ 57 FPS and P95 ≤ 20 ms;
- golden tests identical on ARM;
- timer within 1 s;
- memory stable.

### Automated (build host x86_64, Godot 4.7.2; not a device)
- Full client test suite: **160 passed, 0 failed**, headless, run after 3.6.
- The subphase results above (3.4–3.6) stand: UI flow, the Large view flow, deterministic captures, Go tests.
- Perf numbers are host (llvmpipe) only.
- No tests were repeated for the closure.

### Final Phase 3 build
`build/android/pacman-arena-0.3.0-phase3-debug.apk`:
- versionName `0.3.0-phase3`, versionCode 6 (only the label changed in `export_presets.cfg`);
- debug-signed, arm64-v8a and armeabi-v7a;
- `apksigner` verified;
- SHA-256 `9f378fbcba49fcbe4d032e3232442e16cf81b261f5aaaa97370e43b06f5de209`.

It differs from the device-tested 3.5 APK only by:
- the 3.6 Arena Server files (`src/server/match_host.gd`, `server_match.gd`), which the phone app's offline flow never runs;
- the version label.

The final APK itself was not run on a device. It is not committed (`/build/` is ignored).

### Phase 3 closed
- Mode 2 Large Arena: 180 s, ranking by score then items, shared ranks.
- 29 × 37 map, AI roaming.
- Session, timer and leaderboard.
- Camera follow and minimap.
- Setup and results UI.
- Arena Server and backend sync, not deployed.
- `SIM_VERSION` 3 with v2 compatibility confirmed by the reviewer: v2 is valid for Classic and Small Arena, v2 rejects Large Arena, and v3 supports modes 0–2.

**Open items carried forward:**
- On-device measurements (perf script, golden tests on ARM, long stability), to run whenever a device is attached.
- Item respawn (design §5): not implemented.
- Phase 3b (procedural levels): deferred.
- CI is blocked by billing.
