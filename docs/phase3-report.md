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
