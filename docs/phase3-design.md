# Phase 3 design: Arena "large_timed"

Status: **design only, waiting for approval.** No code, simulation or APK change has been made for Phase 3.
Date: 2026-12-03. Baseline: branch `ccr-164bdcad-2r3scs`, client `874a616`, backend `c636058`, build 0.2.2-phase2, `SIM_VERSION` 2.

Approved direction (from the user):

| Item | Value |
|---|---|
| Mode | `large_timed` |
| Length | exactly 180 s |
| Map | a dedicated, larger Arena maze |
| Players | 1 human + 1–7 AI (up to 8 participants) |
| Difficulty | Easy / Normal / Hard, presets unchanged |
| Ranking | final score first, collected item count second |
| Not in this phase | item respawning (needs separate approval) |
| Kept | Classic behaviour, AI stuck detection and recovery, all existing features |

---

## 0. Summary and the one open decision

The plan adds a **new mode id** (`MODE_ARENA_TIMED = 2`), so the existing Arena FFA mode (id 1), Classic (id 0), every golden hash and every saved replay stay byte-identical. The simulation core gets two small additive changes, both inert for modes 0 and 1:
- a per-pac **collected-item counter** for the tie-break;
- a hook the core calls on pickup.

**Decision needed before 3.2: the maze will be empty long before 180 s.** I measured how fast the Phase 2.2 bots clear today's mazes (10 seeds per row, script run against the current build; nothing committed):

| Maze | Items | 2 players | 4 players | 8 players |
|---|---|---|---|---|
| `test:arena_8p` 21 × 19, Normal | 176 | 16 s | 9 s | **6 s** |
| `test:arena_8p` 21 × 19, Hard | 176 | 21 s | 14 s | 6 s |
| Classic maze A 21 × 24, Normal | 178 | 16 s | 9 s | – (4 spawns) |

- With 8 players the pacs eat about **1 item per tick** together (≈ 29 items/s).
- Lasting 180 s would need roughly 5 000 items: a maze of about 100 × 100 tiles, which no phone can show.
- The largest maze that still fits a portrait phone without scrolling (29 × 37, §2) holds about 450–550 items. That is roughly **20 s with 8 players and 45–60 s with 2** (estimate, to be measured in 3.2).

After the last item is gone, power orbs are gone too, so nobody can eat ghosts or rivals. Scores freeze, and only ghosts move with intent. As specified ("emptying all collectibles must not end the match early", "no respawning"), a typical 1 + 7 match would therefore have **2½ minutes of play in which nothing can change the ranking**.

Options (my recommendation first):

| | Option | Sim impact | Needs your approval |
|---|---|---|---|
| A | **Build Phase 3 as specified, with item respawn designed but switched off** (`Ruleset.item_respawn_ticks = 0`). Measure the empty-maze time on the real map in 3.3, then decide whether to switch respawn on (subphase 3.R) | none until switched on | only for switching it on |
| B | Accept the empty endgame as is | none | – |
| C | A much larger maze with a camera that follows the player (about 61 × 61) | none in the sim; large view, input and readability work; still empties in about 60–90 s with 8 players | yes (scope) |
| D | A different scoring source after the maze is empty (for example: survival points, or power orbs only, returning on a timer) | new rules | yes (rules) |

This document assumes **A**. Everything up to and including subphase 3.6 is identical under A and B.

---

## 1. Current state (review)

### 1.1 Architecture relevant to Arena
| Layer | Files | Role today |
|---|---|---|
| Rules data | `src/core/rules/ruleset.gd`, `difficulty.gd`, `match_config.gd` | `Ruleset.match_ticks` is already `30 * 180` = 5 400 (180 s at 30 Hz). The `Difficulty` presets use `Ruleset.defaults(mode)`, so they apply to any non-Classic mode unchanged. `MatchConfig.mode` is a `u8` in the ticket and replay bytes |
| Mode rules | `src/core/sim/game_mode.gd`, `modes.gd` | Hooks for setup, death, respawn, level clear, end and placements. `ArenaFfaMode.check_end` ends on `items_left == 0` **or** time. `placements()` = score, then slot. `Modes.create()` maps **any unknown id to Arena FFA** (risk R4) |
| Core | `src/core/sim/simulation.gd`, `src/core/state/*.gd` | Step: inputs → timers → movement → pickups → collisions → level progress (`on_level_cleared`) → end check → `tick += 1`. `PacState` has `pellets_eaten`, but **no power-orb count** |
| Levels | `src/levelgen/test_mazes.gd`, `classic_mazes.gd`, `level_catalog.gd` | Arena uses `test:arena_8p`: 21 × 19, the 4-spawn `arena_small` plus 4 spawns added in code, 176 items. A replay stores a `level_ref` string; the verifier rebuilds the level from it |
| Session / UI | `src/game/game_setup.gd`, `game_session.gd`, `src/ui/main_menu.gd`, `hud.gd`, `game_screen.gd`, `overlay.gd`, `src/view/*` | `GameSetup.arena()` → mode 1 on `test:arena_8p`. The HUD shows TIME and RANK for any non-Classic mode. `GameSession.seconds_left()` is keyed to `MODE_ARENA_FFA` only. The results screen is an overlay menu listing placement and score. The view fits the whole maze into the screen (`GameView.fit`) |
| AI | `src/ai/bots/simple_bot.gd`, `src/ai/ghosts/ghost_brain.gd`, `src/ai/nav_monitor.gd`, `tools/ai/stuck_scan.gd` | Phase 2.2 navigation fixes, plus stuck detection and recovery by normal movement. `SimpleBot.new()` is the frozen golden reference; game and server bots use `stable_nav` |
| Server | `src/server/server_match.gd`, `match_host.gd`; backend `nakama/internal/matchcfg/matchcfg.go` | Server bots use `SimpleBot.navigator()`. The backend knows `ModeClassic = 0` and `ModeArenaFFA = 1`, and `CurrentSimVersion = 2` |
| Determinism | `tests/determinism/golden/sim_v2.json`, `src/diagnostics/determinism_suite.gd` | 5 scenarios (1 Classic, 4 Arena FFA on `arena_small`), each with a final hash, tick chain and checkpoints every 900 ticks |

### 1.2 Phase 2 Arena rules that change
- **Early end on an empty maze:** must not happen in `large_timed`. It stays in FFA mode 1 (golden scenarios, existing replays, tests).
- **Tie-break by slot:** `large_timed` uses score, then items collected, then a shared rank (§4.3).
- **Map:** `large_timed` uses a new catalog entry. `test:arena_8p` stays.

### 1.3 Simulation boundary for Phase 3
Changes go in this order of preference:
1. outside `src/core` (session, UI, AI, levels);
2. new code in `src/core` used only by mode 2;
3. changes to shared core paths that keep modes 0 and 1 byte-identical.

No existing core behaviour changes.

A side note: `ArenaFfaMode` tests `tick >= match_ticks` **before** `tick += 1`, so an FFA match runs 5 401 steps (`state.tick` ends at 5 401). The golden FFA scenarios stop the driver at 5 400 ticks, so this never shows. Mode 1 stays as it is; mode 2 is defined to end after exactly 5 400 steps (§4.2).

---

## 2. The large Arena maze

### 2.1 Size and screen fit
The current renderer fits the whole maze in the safe area, and Phase 3 keeps that (no camera, no scrolling). Fit at the test phone's 1220 × 2712:

| Maze | Portrait tile size | Landscape tile size | Items (approx.) |
|---|---|---|---|
| 21 × 24 (Classic) | 58 px | 45 px | 178 |
| **29 × 37 (proposed)** | **42 px** | **≈ 30 px** (37 rows in ≈ 1 100 px) | 450–550 |
| 33 × 45 | 37 px | 24 px (too small) | 650–750 |

The proposal is 29 × 37: the largest size that keeps landscape tiles ≥ 28 px (a pac ≈ 1.6 tiles of thumb travel) and portrait tiles ≥ 40 px. On a 720 × 1600 phone this is ≈ 24 px portrait; acceptance is checked on the smallest device in the test matrix.

### 2.2 Layout rules
These are the existing validation rules, plus Arena-specific ones. All are checked by a new level test (`level_catalog_test`).
- **Original** hand-made layout (RISK-8: no copy of any existing maze), mirrored left/right like the existing mazes. An ASCII draft is the first deliverable of 3.2.
- **8 pac spawns,** spread so that for every spawn:
  - the BFS distance to the nearest other spawn is ≥ 8 tiles;
  - the BFS distance to the house exit is ≥ 10 tiles;
  - the spread of each spawn's distance to its nearest 25 % of items is ≤ 15 % (a fair start).
- **One ghost house** with a gate and 4 ghost spawns in the centre. `ghost_count` stays 4 (difficulty presets unchanged).
- **2 wrap tunnels** (left/right), at rows that do not pass the house.
- **8 power orbs** (Arena FFA today has 4 for up to 8 players).
- **No dead ends** (the Phase 2.2 root cause 2 started in a dead-end pocket), **no open 2 × 2 blocks**, every item reachable, the house exit found, a bonus tile under the house.
- Degree-3+ junctions at most 6 tiles apart on every corridor, so bots and players have route choices.

### 2.3 Catalog and versioning
- New constant `LevelCatalog.ARENA_LARGE := "arena:large_v1"`, built by `src/levelgen/arena_mazes.gd` (new). `max_players("arena:large_v1") == 8`.
- The ref is versioned: any later change to the layout gets a new ref (`arena:large_v2`), so old replays still verify against `v1`.
- The level checksum is recorded in the new golden scenarios (§5.3), so an accidental edit fails a test.

---

## 3. Technical implementation breakdown

### 3.1 Files and modules

| Area | File | Change | Kind |
|---|---|---|---|
| Rules | `src/core/rules/match_config.gd` | `const MODE_ARENA_TIMED := 2` | additive |
| Rules | `src/core/rules/ruleset.gd` | **none** in 3.1 (`match_ticks` is already 5 400). 3.R only: an `item_respawn_ticks` field, which changes the ruleset bytes (see R2) | – |
| Modes | `src/core/sim/modes.gd` | New `ArenaTimedMode`: `check_end` (time only), `on_level_cleared → false`, `placements()` (§4.3), `on_item_collected()`. `create()` returns `null` for an unknown id instead of falling back to FFA | additive + hardening |
| Modes | `src/core/sim/game_mode.gd` | New no-op hook `on_item_collected(sim, pac, item)`; new `END_*` not needed (`END_TIME` reused) | additive |
| Core | `src/core/sim/simulation.gd` | `_pickup()` calls `mode.on_item_collected(...)`: one line, after the existing bookkeeping. The constructor fails cleanly when `Modes.create` returns `null` | additive |
| State | `src/core/state/sim_state.gd` | `items_collected: PackedInt32Array` (per pac), **serialized only when non-empty**, after the existing fields. Modes 0 and 1 never fill it, so their bytes and hashes do not change | additive (see R1) |
| Levels | `src/levelgen/arena_mazes.gd` (new), `level_catalog.gd` | The large map and its ref | additive |
| Session | `src/game/game_setup.gd` | `GameSetup.arena_timed(difficulty, bots)` with mode 2 and `arena:large_v1`. `arena()` stays | additive |
| Session | `src/game/game_session.gd` | `seconds_left()` and the end-of-match handling accept mode 2. `is_timed()` helper. Rank helper with ties | small |
| UI | `src/ui/main_menu.gd` | Arena setup screen (§6.1) | change |
| UI | `src/ui/hud.gd` | Timer with last-10-seconds state; compact live leaderboard (§6.2) | change |
| UI | `src/ui/leaderboard.gd` (new) | The live leaderboard control, shared with the results screen | new |
| UI | `src/ui/game_screen.gd`, `overlay.gd` | Results screen (§6.3); the timer-end banner | change |
| UI | `src/ui/perf_test.gd` | The Arena frame-rate run moves to `large_timed` 1 + 7 (the old run is kept as a second Arena entry) | change |
| View | `src/view/maze_layer.gd`, `items_layer.gd`, `actors_layer.gd` | Expected none; verified for 29 × 37 (render-to-texture size and MultiMesh count ≈ 550) | check |
| AI | `src/ai/bots/simple_bot.gd` | **Empty-maze behaviour** (§4.5): roam and evade when no item is left, instead of standing still or circling, only when `stable_nav`. The reference bot is unchanged | bot-side |
| AI | `src/ai/nav_monitor.gd`, `tools/ai/stuck_scan.gd` | Configs for `large_timed` (1 + 1, 1 + 3, 1 + 7 per difficulty); the "circling" rule needs an empty-maze allowance (§4.5) | tools |
| Server | `src/server/server_match.gd`, `match_host.gd` | Accept mode 2 in tickets, level ref by mode; bots unchanged | small |
| Backend | `nakama/internal/matchcfg/matchcfg.go` (+ tests) | `ModeArenaTimed = 2`, validation of allowed modes, interop fixture for a mode-2 ticket. **No deploy** | small |
| Tests | see §5 | new and extended | – |
| Docs | `docs/03-game-design.md`, `05-multiplayer-architecture.md`, `09-testing-strategy.md`, phase 3 report | rules and test rows | docs |

### 3.2 What is deliberately **not** changed
- `Movement`, collisions, the ghost AI (`GhostBrain`), scoring values, the turn buffer and cornering.
- `Ruleset` bytes for modes 0 and 1, `Replay` format, `PROTOCOL_VERSION`.
- `ArenaFfaMode` and `test:arena_8p`, which remain reachable from the menu, tests and replays.
- Classic, in any way.

---

## 4. Rules specification (mode 2, `large_timed`)

### 4.1 Setup
- Every pac starts at its own spawn (slot `i` → `pac_spawns[i]`) with a spawn shield, as in FFA.
- No lives: unlimited respawns after `pac_respawn_ticks`, as in FFA.
- `items_collected[i] = 0`.

### 4.2 Time and end
- `match_ticks = 5400`: the default ruleset, identical for all three presets.
- The match ends in the step where `state.tick == match_ticks - 1`, **before** `tick += 1`. So exactly **5 400 steps** are simulated, `state.tick` reads 5 400 afterwards, and that equals 180.000 s at 30 Hz.
- Wall-clock time differs only by pause time (the session does not tick while paused or in the background).
- `check_end` never ends on `items_left == 0`; `on_level_cleared` returns `false`, so the level does not reload. With an empty maze, ghosts keep running their scatter/chase schedule and pacs keep moving.
- The READY countdown (`GameSession.READY_SECONDS`) is not part of the 180 s.

### 4.3 Ranking
Ordered by:
1. `score`, highest first;
2. `items_collected` (pellets + power orbs this pac picked up; the bonus fruit is not counted), highest first;
3. if both are equal, the players **share the rank** (for example, two players shown as "2=" and the next as 4th). The list order within a tie is by slot, only so that it is deterministic.

`placements()` returns the ordered slots. A new `ranks()` returns the shared rank per slot. The HUD, the results screen and the server's result report use `ranks()`.

### 4.4 Items with an empty maze
- No respawn in Phase 3.
- The bonus fruit still spawns at 30 % and 70 % eaten (existing rule), once each.
- With `item_respawn_ticks > 0` (3.R, needs approval): an eaten pellet or power orb returns after that many ticks, unless a pac stands on the tile. Collected counts and scores apply as normal. The value would come from the 3.3 measurement.

### 4.5 AI on the large map
`SimpleBot`, `stable_nav` only:
- When `items_left == 0` (and no bonus fruit is up), the bot has no BFS goal.
  - Today it falls back to `_escape_dir`, which is fine near ghosts but drifts or stands far from them.
  - New behaviour: **roam**. Pick a random reachable tile ≥ 12 steps away (the same helper the stuck recovery uses), walk there with normal ghost avoidance, then repeat.
  - Hard bots keep hunting rivals only while they hold power (unchanged).
- The stuck detection and recovery thresholds stay as they are; the scan must show 0 recoveries needed on the large map.
- `NavMonitor` "circling" (≤ 4 distinct tiles in 10 s) stays an error during the item phase. In the empty phase, roaming covers far more tiles than 4, so no allowance should be needed. If one is needed, it must be justified in the report and not silently loosened.

---

## 5. Testing strategy

### 5.1 Determinism and replay compatibility (gate for every subphase that touches `src/core`)
| Check | How | Pass |
|---|---|---|
| Existing golden hashes unchanged | `tests/determinism/golden_test.gd` against `sim_v2.json` (5 scenarios: final, tick chain, checkpoints) | byte-identical; `sim_v2.json` **not regenerated** |
| Existing replays verify | the replay tests, plus a stored Phase 2 Arena and Classic replay checked in as fixtures before 3.1 starts | `ok` |
| Fuzz | `tools/fuzz/run_parallel.py --seeds 1000` | 0 failures, 550 800 ticks, identical to the baseline |
| Unknown mode rejected | verifier with `mode = 7` | fails with a clear error (today it would silently run FFA) |
| New golden scenarios | 3 new scenarios in a new file `sim_v2_timed.json` (not appended to `sim_v2.json`): 2 scripted, 8 scripted, 8 reference bots on `arena:large_v1`, 5 400 ticks | recorded on x86-64, re-run on ARM64 and on the Xiaomi (device test screen) with identical hashes |
| Cross-check | a mode-2 replay recorded by the client verifies on the headless server build | `ok` |

### 5.2 Test cases per subphase, with acceptance criteria

**3.0 Baseline freeze**
- Record the current golden results, fuzz totals, test count (98) and UI checks (30/31) in `results/phase3/baseline.json`.
- Store one replay per mode as fixtures.
- **Accept:** baseline committed; all of it reproduces.

**3.1 Mode 2 in the simulation**
| Test | Accept |
|---|---|
| `test_timed_mode_runs_exactly_180_seconds` | ends after 5 400 steps; `state.tick == 5400`; `end_reason == END_TIME`; for every difficulty |
| `test_timed_mode_does_not_end_on_empty_maze` | a tiny test maze emptied at about tick 300: the match continues to 5 400; no level reload; `items_left` stays 0; the bonus fruit spawns at most twice |
| `test_timed_placements_score_then_items` | constructed states: higher score wins; equal score → more items wins; both equal → shared rank, slot order |
| `test_items_collected_counts_pellets_and_power_only` | the counter rises with pellets and power orbs and not with the fruit, ghosts or rivals; per pac; survives `serialize`/`restore` |
| `test_ffa_and_classic_bytes_unchanged` | `SimState.serialize()` for modes 0 and 1 is byte-identical to the 3.0 baseline over 5 400 ticks |
| `test_difficulty_presets_identical_for_mode_2` | `Difficulty.ruleset(2, d).checksum() == Difficulty.ruleset(1, d).checksum()`; `identify` works for mode 2 |
| replay round-trip + tamper for mode 2 | ok; a tampered score or ruleset is rejected |
| invariant fuzz extended to mode 2 | 1 000 seeds, 0 violations |
| **Gate** | §5.1, all rows |

**3.2 Large map**
| Test | Accept |
|---|---|
| layout validation (`level_catalog_test`) | every rule in §2.2; 8 spawns |
| spawn fairness | distances and item-share spread within §2.2 limits |
| screen fit (UI flow) | at 1220 × 2712 portrait, 2712 × 1220 landscape and 720 × 1600: tile size ≥ 40 / 28 / 24 px; the whole maze, HUD and controls fit the safe area with no overlap |
| clear-time measurement | 10 seeds × {1 + 1, 1 + 3, 1 + 7} × 3 difficulties; reported in the 3.2 report → input for the decision in §0 |

**3.3 AI on the large map**
| Test | Accept |
|---|---|
| stuck scan, `large_timed` configs (9), 30 min each | 0 frozen / circling / housed episodes; 0 bot recoveries |
| empty-maze behaviour | after `items_left == 0` every bot covers ≥ 20 distinct tiles per 10 s and none is caught by `NavMonitor` |
| existing navigation tests | `npc_navigation_test` still passes on the old mazes |
| full matches | 1 + 7 on each difficulty: 180 s, every bot scores > 0, the replay verifies |
| difficulty ordering | 200 matches, 1 Hard bot vs 1 Easy bot: Hard wins ≥ 60 % |

**3.4 Session, timer, live leaderboard**
| Test | Accept |
|---|---|
| `seconds_left` | 180 at the start (shown 3:00), counts down, 0 at the end; frozen while paused and in the background |
| frame-rate independence (existing test, extended to mode 2) | identical hashes at 60 / 30 / 144-90 Hz and with jittery frames |
| live leaderboard | matches `ranks()` every tick in a 1 + 7 bot match; ties shown as shared; updates at most 4 × per second (no per-frame relayout) |
| UI flow | the timer in the last 10 s, the leaderboard visible in portrait and landscape, no overlap with the D-pad |

**3.5 Setup and results screens**
| Test | Accept |
|---|---|
| UI flow: Arena setup | map (Large 3:00 / Small classic rules), difficulty and AI count (1–7) are selectable by touch and D-pad; settings persist; Back returns |
| UI flow: results | after a match (driven by bots, shortened with a test-only ruleset override) the screen shows rank, score and items for all players; ties shown; Play again and Main menu work; Back works |
| Old Arena still playable | the "Small" map starts mode 1 on `test:arena_8p` as in 0.2.2 |
| Classic unchanged | the existing Classic UI flow checks pass unchanged |

**3.6 Server and backend sync**
| Test | Accept |
|---|---|
| Go: `matchcfg` parse/serialize, mode 2 | round-trip; unknown modes rejected |
| interop fixture | a mode-2 ticket from Go parses in GDScript (`ticket_test`) |
| server test | a headless server match in mode 2 with 8 bots runs 5 400 ticks and reports results ordered by `ranks()` |
| **no deploy** | nothing changes on any VPS |

**3.7 Device run and report** (an APK only after you approve it)
| Test | Accept |
|---|---|
| Performance test, `large_timed` 1 + 7 on the Xiaomi | ≥ 57 FPS average, P95 ≤ 20 ms, input pipeline OK, 0 mouse clicks |
| 180 s match on the device | the timer matches a stopwatch within 1 s (no pauses) |
| 20–30 min stability (existing checklist §6) with `large_timed` | no crash; memory stable |
| Full suite, fuzz, UI flow, scans | all pass; golden hashes unchanged |

### 5.3 Long-running checks
- `stuck_scan` gets the `large_timed` configs: 1 min each in CI, 30 min each per milestone.
- A "180 s match soak": 500 bot matches per difficulty, checking that each ends at exactly 5 400 ticks and its replay verifies.

---

## 6. UI design

The existing visual identity stays: `UiTheme` buttons and choices, `Palette` colours (one colour per pac slot, gold for highlights), the same fonts, portrait and landscape layouts, safe areas, and D-pad and Back support on every screen.

### 6.1 Arena setup (main menu → "Arena vs AI")
```
 ┌──────────────────────────────┐
 │          ARENA vs AI         │
 │                              │
 │  Map        [ Large · 3:00 ] │  ← choice: Large · 3:00 (default) / Small · classic rules
 │  Difficulty [   Normal     ] │  ← existing choice
 │  AI         [ 1 2 3 4 5 6 7 ]│  ← existing choice, default 7
 │                              │
 │  180 s · highest score wins  │  ← one rule line (changes with the map)
 │  ties: most items collected  │
 │                              │
 │        [   START   ]         │
 │        [   Back    ]         │
 └──────────────────────────────┘
```
- The choices persist in `GameSettings` (new key `arena_map`; the default for new and upgraded installs is Large).
- With "Small" the screen and game are exactly the 0.2.2 Arena.

### 6.2 In-game: timer and live leaderboard
Portrait (HUD bar on top, as today):
```
 ┌──────────────────────────────┐
 │ SCORE 1 240   TIME 2:14  ⏸   │  ← existing HUD bar; RANK moves into the board
 │ ┌───────────┐                │
 │ │1 AI 3 1320│                │  ← leaderboard: top 3 + you, top-left over the maze,
 │ │2 You 1240 │                │    semi-transparent; your row highlighted in gold;
 │ │3 AI 5 1180│                │    colour square per pac slot; tap to collapse to
 │ └───────────┘                │    "You 2/8"
 │        (maze 29 × 37)        │
```
Landscape: the board sits in the side HUD column under TIME (there is room there today).

Timer:
- `m:ss`, rounded up (3:00 at the start, never 0:00 while still playing).
- Last 10 s: the text turns gold and pulses once per second, plus a short tick sound (respects the sound setting).
- At 0: a "TIME!" banner for 1.5 s, then the results.

The leaderboard refreshes at most 4 × per second and only when the order or a shown score changes (the HUD already caches its text; same approach).

### 6.3 Match results
```
 ┌──────────────────────────────┐
 │          MATCH OVER          │
 │      You placed 2nd of 8     │  ← gold; "2nd= of 8" on a tie
 │                              │
 │  #  Player   Score   Items   │
 │  1  AI 3     1 320    112    │  ← colour square per slot
 │  2  You      1 240    118    │  ← highlighted row
 │  3  AI 5     1 180     97    │
 │  …                            │
 │  8  AI 2       310     40    │
 │                              │
 │  Ghosts 3 · Rivals 1 · Deaths 2   (your line)
 │  Normal · Large · 3:00 · Replay saved
 │                              │
 │  [ Play again ]  [ Main menu ]│
 └──────────────────────────────┘
```
- Built from `ranks()`, so the server and offline results agree.
- On narrow screens the Items column stays; the stats line wraps (same autowrap fix as the 0.2.2 perf screen).

---

## 7. Architecture impact assessment

| Area | Impact | Notes |
|---|---|---|
| Simulation core | **Low, additive** | New mode class, one hook call in `_pickup`, one optional state array, an unknown-mode error. No change to the order of operations, movement, collisions or RNG use |
| Determinism | **None for modes 0 and 1** if R1 is respected; new goldens for mode 2 | `SIM_VERSION` stays 2 (the rule is "bump when an existing golden hash changes"; none does). Alternative in R2 |
| Replay format | none | The mode byte and level ref already exist |
| Network protocol | none | `PROTOCOL_VERSION` unchanged; the snapshot carries `SimState`, which grows only in mode 2 |
| Backend | low | One constant + validation + fixture |
| Rendering | low–medium | 3× the items and maze area; the MultiMesh and render-to-texture handle it, but it must be measured on the device (R6) |
| UI | medium | One new control (leaderboard) and two reworked screens |
| AI | low–medium | The roaming behaviour; new scan configs |
| Android | none expected | Same export, permissions, ABIs |

---

## 8. Risks and dependencies

| # | Risk | Likelihood / impact | Mitigation |
|---|---|---|---|
| R0 | **Empty maze for most of the 180 s** (§0) | certain / high (gameplay) | Your decision. Measured in 3.2; respawn designed behind a switch (3.R) |
| R1 | The added state field changes FFA/Classic hashes by accident | medium / high | Serialize it only when non-empty; `test_ffa_and_classic_bytes_unchanged`; golden gate on every core commit |
| R2 | 3.R adds `item_respawn_ticks` to `Ruleset.to_bytes()` → **every ruleset checksum and replay header changes** | certain if 3.R happens / high | Do 3.R as a new `Ruleset.FORMAT` 2 that is read only for mode 2, or bump `SIM_VERSION` to 3 with new goldens. Decided at 3.R, after your approval |
| R3 | Old builds (0.2.x) treat mode 2 as FFA (`Modes.create` default) | low (offline only; no online play yet) / medium | Unknown modes rejected from 3.1 on; the backend validates modes; `SIM_VERSION` checks stay |
| R4 | Off-by-one in the end tick (FFA runs 5 401 steps) copied into mode 2 | medium / low | An explicit 5 400-step test; FFA left as it is and documented |
| R5 | Bots behave badly on the new map (dead time, pockets, tunnels) | medium / medium | No dead ends by rule; 9 scan configs × 30 min; roaming behaviour; stuck recovery kept |
| R6 | Frame rate with 8 pacs + 4 ghosts on a 29 × 37 maze on mid-range phones | low–medium / high | Perf test on `large_timed` 1 + 7 at the start of 3.4 (the build machine is not device data); budget 60 FPS on the Xiaomi |
| R7 | Readability: 30 px tiles in landscape on 6" phones | medium / medium | Screenshots in 3.2; the 720 × 1600 check; fallback 27 × 33 |
| R8 | Arena matches 30× longer → long CI test times | certain / low | Test-only ruleset overrides for UI and session tests; the full 180 s only in the soak and scans |
| R9 | Fairness: the spawn position decides the match | medium / medium | Fairness checks in §2.2; slot → spawn could later be shuffled with the match RNG (rule change, not in Phase 3) |
| R10 | Server and backend drift | low / medium | 3.6 in the same branch, interop fixture, README sync |

Dependencies:
- Your decision on §0 before 3.2 ends (it affects the map size goal), and before 3.R.
- Godot 4.7.2 and the Android export unchanged.
- The Xiaomi for 3.7.
- CI is still blocked by billing; everything runs locally, as in Phase 2.

---

## 9. Estimated implementation order

| Step | Content | Depends on | Estimate* |
|---|---|---|---|
| 3.0 | Baseline freeze, fixtures | – | 0.5 day |
| 3.1 | Mode 2 in the sim + tests + new goldens | 3.0 | 1.5–2 days |
| 3.2 | Large map design (ASCII review with you), validation, fit screenshots, clear-time measurement → **decision on §0** | 3.1 | 2–3 days |
| 3.3 | AI roaming, scans on the new map | 3.2 | 1–2 days |
| 3.4 | Session, timer, live leaderboard, perf check | 3.1, 3.2 | 2 days |
| 3.5 | Setup and results screens, UI flow | 3.4 | 1.5–2 days |
| 3.6 | Server and backend sync (no deploy) | 3.1 | 0.5–1 day |
| 3.7 | Full verification, report, APK **after approval**, device checklist | all | 1 day + device time |
| 3.R | Item respawn (**only if approved**) | 3.3 measurements | 1.5–2 days |

\*One developer; indicative only.

Each step ends with:
- the full suite, golden hashes and fuzz;
- a commit on `ccr-164bdcad-2r3scs`;
- a short note in the Phase 3 report.

No merge into main and no deploy at any point.

---

## 10. Questions for approval
1. The §0 decision: option A (recommended), B, C or D?
2. The map size: 29 × 37 without scrolling, OK?
3. Ties: a shared rank when score and items are equal (recommended), or should a third key decide (for example, fewer deaths, then slot)?
4. Keep the old small Arena as a second map choice (recommended), or hide it?
5. `SIM_VERSION`: keep 2 with additive goldens for mode 2 (recommended), or bump to 3 for the new mode?
