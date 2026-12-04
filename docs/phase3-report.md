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
