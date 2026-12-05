# Phase 3 design: Arena "large_timed"

Status: **APPROVED (2026-12-03): revision 3 as committed in `afbc343d93acbc6575a819d1a815d6464b6866a0`. Implementation not started; it needs a separate explicit authorization.** No gameplay, simulation, camera, minimap, test, APK or backend change has been made for Phase 3. The decisions below are frozen; any change to them needs a new approval.
Date: 2026-12-03. Baseline: branch `ccr-164bdcad-2r3scs`, client `874a616` (code) / `9b4bb8a` (design rev. 2), backend `c636058`, build 0.2.2-phase2, `SIM_VERSION` 2.

## 0. Decisions

| # | Topic | Decision |
|---|---|---|
| D1 | Mode | `large_timed`, new mode id `MODE_ARENA_TIMED = 2` |
| D2 | Length | Exactly 180 s (5 400 simulation ticks at 30 Hz). The match keeps running when the maze becomes empty |
| D3 | Item respawn | Designed as an optional future extension (§5), **disabled and not implemented in Phase 3**. Implementing it needs separate approval |
| D4 | Map | Dedicated **29 × 37** map. **"No scrolling" means the map is never scaled down just to fit on one screen; it does not forbid camera movement.** The Large Arena is drawn at the same tile scale as Classic on that screen and orientation. Wherever the map is then larger than the visible area, camera follow is on (D10). Readability and tile size are validated on the Xiaomi (1220 × 2712) and at 720 × 1600. **27 × 33 only as a fallback**, if the readability review fails (§2.4) |
| D10 | Camera and minimap | **Large Arena only**, when the map exceeds the visible area:<br>• smooth camera follow that keeps the human pac about centred;<br>• the camera clamped to the map, so no empty space outside the map is ever shown;<br>• a minimap in a screen corner showing the whole map, the human and all opponents.<br>The minimap is informational only: touching it does nothing, neither moving the camera nor steering. Everything is **presentation-side**: no effect on simulation coordinates, collisions, RNG, state hashes or replays. **Classic and Small Arena keep the fixed fit-to-screen camera and have no minimap (Phase 2.2 behaviour exactly)** |
| D5 | Ranking | 1. final score, descending; 2. collected items, descending; exact ties on both **share a rank**. No third criterion (deaths are not used) |
| D6 | Players | 1 human + 1–7 AI; Easy / Normal / Hard presets unchanged |
| D7 | Existing Arena | Stays selectable as the **Small** map and keeps Phase 2.2 behaviour **exactly** (mode 1, `test:arena_8p`, same rules, bots, HUD and results). Only **Large** uses the new 180 s rules |
| D8 | Simulation version | **`SIM_VERSION` 3** for the new simulation. Golden hashes and replays of `SIM_VERSION` 2 stay valid. New independent golden scenarios for mode 2. Old clients must not be able to read mode 2 as the old Arena mode (§4) |
| D9 | Kept | Classic behaviour, AI stuck detection and recovery, all existing features, Android compatibility, visual identity |

(D10 is listed under D4 because the camera is what lets the large map keep a readable tile size.)

**Known consequence of D2 + D3** (from rev. 1, measured with the Phase 2.2 bots):
- Today's 176-item maze empties in about 6 s with 8 players, 9–14 s with 4, and 16–21 s with 2.
- The 29 × 37 map (about 450–550 items, estimated) should empty in about 20 s with 8 players and about 45–60 s with 2.
- After that, only the bonus fruit (if still up) can change scores, so the ranking is mostly decided early.
- This is accepted for Phase 3. The 3.2 measurement on the real map is the input for a later decision on §5.

---

## 1. Current state (review)

### 1.1 Architecture relevant to Arena
| Layer | Files | Role today |
|---|---|---|
| Rules data | `src/core/rules/ruleset.gd`, `difficulty.gd`, `match_config.gd` | `Ruleset.match_ticks` is already `30 * 180` = 5 400. The `Difficulty` presets use `Ruleset.defaults(mode)`, so they apply to any non-Classic mode unchanged. `MatchConfig` is 13 bytes: `u16 sim_version, u8 mode, i64 seed, u8 players, u8 ghosts` |
| Mode rules | `src/core/sim/game_mode.gd`, `modes.gd` | Hooks for setup, death, respawn, level clear, end and placements. `ArenaFfaMode.check_end` ends on `items_left == 0` **or** time. `placements()` = score, then slot. `Modes.create()` maps **any unknown id to Arena FFA** |
| Core | `src/core/sim/simulation.gd`, `src/core/state/*.gd` | Step: inputs → timers → movement → pickups → collisions → level progress → end check → `tick += 1`. `PacState` has `pellets_eaten` but no power-orb count. `SimState.serialize()` (the hashed state) **does not contain `sim_version`** |
| Version checks | `src/core/version.gd`, `src/core/io/replay_verifier.gd`, `src/net/match_ticket.gd` | The verifier rejects `r.sim_version != SIM_VERSION` (`sim_version_mismatch`). Tickets are rejected on `config.sim_version != SIM_VERSION`. The golden test and the device test runner load `golden/sim_v%d.json` for the build's `SIM_VERSION` |
| Levels | `src/levelgen/test_mazes.gd`, `classic_mazes.gd`, `level_catalog.gd` | Arena uses `test:arena_8p` (21 × 19, 176 items, 8 spawns). A replay stores a `level_ref` and the level checksum |
| Session / UI | `src/game/game_setup.gd`, `game_session.gd`, `src/ui/main_menu.gd`, `hud.gd`, `game_screen.gd`, `overlay.gd`, `src/view/*` | `GameSetup.arena()` → mode 1 on `test:arena_8p`. The HUD shows TIME and RANK for non-Classic modes. `GameSession.seconds_left()` is keyed to `MODE_ARENA_FFA`. The results screen is an overlay listing placement and score |
| View | `src/view/game_view.gd`, `maze_layer.gd`, `items_layer.gd`, `actors_layer.gd`, `fx_layer.gd`, `interp.gd`; `src/ui/game_screen.gd` `_layout()` | `GameView.fit(avail)` picks one tile size (`cell`) so the **whole** maze fits the area between the HUD and the D-pad; there is no camera.<br>• The maze is drawn once into a `SubViewport` texture; pellets are a MultiMesh.<br>• Actors are interpolated between ticks (`Interp`), unwrapped next to tunnels, and clipped to the maze rectangle.<br>• The project uses `canvas_items` stretch with a 720 × 1280 base and `expand`: the Xiaomi (1220 × 2712) and a 720 × 1600 phone both get a **720 × 1600 canvas** in portrait (scale 1.69 vs 1.0) and a 2 846 × 1 280 canvas in landscape (scale 0.95 vs 0.56) |
| AI | `src/ai/bots/simple_bot.gd`, `src/ai/nav_monitor.gd`, `tools/ai/stuck_scan.gd` | Phase 2.2 navigation fixes, plus stuck detection and recovery. `SimpleBot.new()` is the frozen golden reference |
| Server / backend | `src/server/*`, `src/net/match_ticket.gd`; backend `nakama/internal/matchcfg/matchcfg.go`, `fleet/fleet.go`, `main.go` | Backend `CurrentSimVersion = 2`. The fleet only allocates servers whose heartbeat `sim_version` equals the requested one. The matchmaker creates `ModeArenaFFA` tickets |
| Determinism | `tests/determinism/golden/sim_v2.json`, `src/diagnostics/determinism_suite.gd` | 5 scenarios (1 Classic, 4 Arena FFA): final hash, tick chain, checkpoints |

### 1.2 Observation (left as is)
`ArenaFfaMode` tests `tick >= match_ticks` before `tick += 1`, so a mode 1 match runs 5 401 steps. This is Phase 2.2 behaviour and stays unchanged (D7). Mode 2 is defined to stop after exactly 5 400 steps (§3.2).

### 1.3 Simulation boundary
Changes go in this order of preference:
1. outside `src/core`;
2. new code in `src/core` used only by mode 2;
3. shared core paths, only where modes 0 and 1 stay byte-identical.

No existing rule, movement, collision, scoring or RNG use changes.

---

## 2. The large Arena map

### 2.1 Size, tile scale and camera (D4, D10)
**What "no scrolling" means:** the 29 × 37 map is **not shrunk to fit one screen**. It is drawn at the **same tile size Classic uses on that screen and orientation** (the reference cell: today's `fit()` result for a 21 × 24 maze in the same play area).
- On an axis where the map is then larger than the play area, **camera follow** is on for that axis.
- On an axis where it fits, the play area is narrowed to the map and centred, exactly as Classic is today.

In both cases nothing outside the map is ever shown (§6.4).

Canvas units are the 720-wide stretch canvas (§1.1). Physical px = canvas × stretch scale. The play area is estimated for the D-pad layout with typical safe-area insets; exact values come from the 3.2 screenshots.

| | Portrait (both phones: canvas 720 × 1600) | Landscape (both phones: canvas 2 846 × 1 280) |
|---|---|---|
| Play area (canvas) | ≈ 704 × 1 060 | ≈ 2 216 × 1 264 |
| Reference cell (Classic 21 × 24) | 33.5 | 52.7 |
| **Tile, physical px: Xiaomi / 720 × 1600** | **57 / 34** (same as Classic today) | **50 / 30** (same as Classic today) |
| 29 × 37 at that cell | 972 × 1 240 | 1 528 × 1 950 |
| Visible tiles | ≈ 21 × 31.6 | all 29 × ≈ 24 |
| Camera | **follows on x (8 tiles of travel) and y (≈ 5.4 tiles)** | x fixed (centred); **follows on y (13 tiles)** |
| Minimap | shown | shown |
| Swipe-only layout (no D-pad) | play area ≈ 704 × 1 414 → y fits; follows on x only | unchanged |

For comparison, the rejected shrink-to-fit would draw 29 × 37 portrait tiles at 24.3 canvas units: 41 px on the Xiaomi and 24 px on 720 × 1600. The fallback 27 × 33 at the reference cell gives 6 tiles of x travel and ≈ 1.4 tiles of y travel in portrait.

**Camera on/off is decided per axis at layout time.** It is re-decided on rotation, resize and D-pad on/off. If neither axis overflows (for example, on a tablet), the Large Arena shows a fixed camera and no minimap, like Classic.

The **Small Arena and Classic always use today's `fit()` path unchanged**, with no camera and no minimap (D7, D10).

### 2.2 Layout rules
Checked by `level_catalog_test` (new cases):
- **Original** hand-made layout (RISK-8), mirrored left/right. The ASCII draft is reviewed with you before it is frozen.
- **8 pac spawns:**
  - BFS distance ≥ 8 tiles to the nearest other spawn;
  - ≥ 10 tiles to the house exit;
  - fair start: for each spawn, the number of items within 12 steps differs by ≤ 15 % between spawns.
- **One ghost house** with a gate and 4 ghost spawns. `ghost_count` stays 4.
- **2 wrap tunnels**, not on the house rows. **8 power orbs.** A bonus tile under the house.
- **No dead ends** (the Phase 2.2 root cause 2 started in one), no open 2 × 2 blocks, every item reachable, the house exit found.
- Junctions (degree ≥ 3) at most 6 tiles apart along any corridor.

### 2.3 Catalog
- `LevelCatalog.ARENA_LARGE := "arena:large_v1"`, built by a new `src/levelgen/arena_mazes.gd`; `max_players == 8`.
- Any later layout change gets a new ref. The level checksum is part of the new golden scenarios.
- The 27 × 33 fallback, if needed (§2.4), gets its own ref `arena:large_v1b`.
- `test:arena_8p` and every other existing ref stay as they are.

### 2.4 Readability review (Xiaomi and 720 × 1600)
All of the following must hold in portrait and landscape. A failure of the tile or collectible rows on the 29 × 37 map switches to the **27 × 33 fallback** (§2.3), and the review is repeated.

| Check | Xiaomi 1220 × 2712 | 720 × 1600 |
|---|---|---|
| Tile size (physical) | ≥ 50 px (reference cell, both orientations) | ≥ 29 px |
| Pellet / power orb / fruit | distinguishable at arm's length (you judge on the device; screenshots for 720 × 1600) | same, from screenshots at 1:1 pixels |
| 8 pac colours + 4 ghosts | distinguishable from each other and from the minimap dots | same |
| HUD, live leaderboard, minimap, D-pad | no overlap with each other; none covers the human pac, except where §6.5 fades the minimap | same |
| Look-ahead | ≥ 8 tiles visible ahead of the human in every direction, except at clamped map edges | same |
| Minimap | readable as in §6.5 | the minimap criteria are measured on this size (smallest physical scale) |

The 720 × 1600 profile is the worst case for physical size, because both phones share the same canvas layout. It is checked with exact-resolution screenshots (the canvas scale is 1.0) and, if one is available, on a real 720 × 1600 phone. A device build for the Xiaomi review needs your approval at that point.

---

## 3. Rules of mode 2 (`large_timed`)

### 3.1 Setup
- Slot `i` starts on `pac_spawns[i]` with the spawn shield, as in FFA.
- No lives, unlimited respawns (as FFA).
- `items_collected[i] = 0`.

### 3.2 Time and end (D2)
- `match_ticks = 5400`: the default ruleset value, identical in all three presets. No ruleset change is needed.
- The match ends in the step where `state.tick == match_ticks - 1`, before `tick += 1`. Exactly **5 400 steps** run; afterwards `state.tick == 5400` (180.000 s).
- The READY countdown is not counted. Pause and background time are not counted (the session does not tick).
- `check_end` never ends on `items_left == 0`. `on_level_cleared` returns `false`, so the level is not reloaded. With an empty maze:
  - ghosts keep their scatter/chase schedule;
  - pacs keep moving;
  - the bonus fruit follows the existing rule (at 30 % and 70 % eaten, once each).

### 3.3 Ranking (D5)
- **Order:** score descending, then `items_collected` descending (pellets + power orbs picked up; the fruit, ghosts and rivals do not count).
- **Shared rank:** players equal on both get the same rank. The next rank skips (1, 2, 2, 4, competition ranking).
- **Display order:** within a tie, players are listed by slot. This is only for a stable display order and does not affect the rank.
- **API:**
  - `placements()` returns the display order.
  - New `ranks()` returns the rank per slot.
  - The HUD, the results screen, `GameSession.human_rank()` and the server result report use `ranks()` in mode 2.
- Mode 1 keeps its Phase 2.2 `placements()` (score, then slot) unchanged (D7).

### 3.4 Collected-item counter
- `SimState.items_collected: PackedInt32Array`, one entry per pac, filled only by mode 2 through a new `GameMode.on_item_collected(sim, pac, item)` hook. `Simulation._pickup()` calls the hook once per eaten pellet or power orb, after the existing bookkeeping.
- Serialization: appended **only when the array is non-empty**, as a tagged trailer (`u8 0x01, u8 n, n × u16`). Modes 0 and 1 never fill it, so their serialized bytes and hashes do not change. `deserialize` reads the trailer only if bytes remain.

### 3.5 AI in mode 2
In `SimpleBot`, with `stable_nav`, and **only in mode 2**:
- When no item and no fruit is left, the bot **roams**: it walks to a random reachable tile ≥ 12 steps away (the same helper the stuck recovery uses), with normal ghost avoidance, then picks the next.
- Hard bots still hunt rivals while powered (unchanged).
- Stuck detection, recovery and their thresholds stay unchanged.
- Bots in modes 0 and 1 are not affected (D7).
- The reference bot `SimpleBot.new()` stays frozen.

---

## 4. `SIM_VERSION` 3: migration and replay compatibility (D8)

### 4.1 What version 3 means
- `SimVersion.SIM_VERSION` becomes **3**.
- Version 3 = version 2 + mode 2 (+ its `items_collected` trailer and `on_item_collected` hook).
- For modes 0 and 1, version 3 produces **byte-identical states** to version 2: same code paths, same RNG calls, no trailer. `sim_version` is not part of the hashed state, so the version-2 golden hashes remain the expected values under the new build.
- `GEN_VERSION` and `PROTOCOL_VERSION` are unchanged. The ticket and replay formats are unchanged; only the version number inside them changes.

### 4.2 Version rules in the new build
| Input | `sim_version` 2 | `sim_version` 3 |
|---|---|---|
| Mode 0 (Classic) | accepted: runs with the v2 rules (identical code) | accepted |
| Mode 1 (Small Arena) | accepted: runs with the v2 rules (identical code) | accepted |
| Mode 2 (Large Arena) | **rejected** (`mode_not_in_version`): mode 2 did not exist in v2 | accepted |
| Mode ≥ 3 (unknown) | **rejected** (`unknown_mode`) | **rejected** (`unknown_mode`) |
| `sim_version` 1 or ≥ 4 | **rejected** (`sim_version_mismatch`), as today | – |

Implementation:
- `SimVersion.SUPPORTED := [2, 3]` and `SimVersion.modes_for(v)` (v2: {0, 1}; v3: {0, 1, 2}).
- `Modes.create()` returns `null` for unknown ids instead of falling back to FFA. `Simulation` / `ReplayVerifier` / `MatchTicket` reject before simulating.
- **Recording:** every new match records `sim_version` 3, in all modes. One rule, no per-mode stamping.
- **Verifying and replaying:** a replay is verified with the version it was recorded with (2 or 3), within `SUPPORTED`.

### 4.3 Old clients cannot misread mode 2
- Old builds (0.1.x–0.2.2, `SIM_VERSION` 2) reject any replay with `sim_version != 2` (`replay_verifier.gd`) and any ticket with `config.sim_version != 2` (`match_ticket.gd`).
- Every mode 2 match is recorded as version 3, and version 2 + mode 2 is rejected by the new build, so **no valid artifact ever carries (v2, mode 2)**. An old client therefore sees a mode 2 replay or ticket as a version mismatch and never runs it as Arena FFA.
- Online, the backend fleet allocates only servers whose heartbeat `sim_version` equals the ticket's. A v2 server is never given a v3 match.
- Covered by tests (§7.1): a mode 2 replay fed to a verifier fixed at v2 rules fails with `sim_version_mismatch`; a handcrafted (v2, mode 2) replay fails in the new build with `mode_not_in_version`.

### 4.4 Golden files
| File | Content | Changed? |
|---|---|---|
| `tests/determinism/golden/sim_v2.json` | The 5 existing scenarios | **never regenerated**; must stay identical |
| `tests/determinism/golden/sim_v3.json` (new) | **Independent mode 2 scenarios only:** `timed2_scripted`, `timed8_scripted`, `timed8_bots` (reference bots), `timed4_mixed`, all on `arena:large_v1`, 5 400 ticks; plus one with the maze emptied early | new |

- The golden test and the device test runner loop over **both** files: v2 scenarios run with `sim_version` 2 configs; the v3 file with version 3.
- In addition, the 5 v2 scenarios are re-run stamped `sim_version` 3 and must give the **same** state hashes. This proves that modes 0 and 1 did not change.
- The cross-architecture check (x86-64, ARM64, 32-bit ARM, the Xiaomi device test screen) is repeated for both files.

### 4.5 Replay compatibility
- **Old replays (v2), all modes:** verify in the new build. Kept as fixtures in `tests/fixtures/replays/` (one Classic, one Small Arena, recorded by 0.2.2 before 3.1 starts).
- **New replays (v3), modes 0 and 1:** verify in the new build. Old builds reject them as a version mismatch. That is accepted: nothing needs forward compatibility, and no leaderboard exists yet.
- **New replays (v3), mode 2:** verify in the new build only.
- **Leaderboard note:** `docs/04-database-schema.md` §5 accepts only the default (Normal) ruleset. It will also have to state the accepted `sim_version` set when Phase 8 builds it; documented, nothing to do now.

### 4.6 Backend migration (implemented in 3.6, not deployed)
- `matchcfg.CurrentSimVersion = 3`, plus `ModeArenaTimed = 2`.
- `Parse` / validation reject unknown modes, and reject mode 2 with `SimVersion < 3`.
- The interop fixture is regenerated with a v3 ticket (and one mode 2 ticket). The v2 fixture is kept for the rejection test.
- The matchmaker keeps creating `ModeArenaFFA` tickets until online `large_timed` is scheduled (Phase 6). Only the version changes.
- **No deploy:** the VPS keeps running whatever it runs; nothing changes there.

---

## 5. Item respawn: optional future extension (D3, not in Phase 3)

Documented so the Phase 3 code does not block it. **Nothing in this section is implemented in Phase 3.**
- **Rule (proposal):** an eaten pellet or power orb returns to its tile `item_respawn_ticks` after it was eaten. It only reappears when no pac is within half a tile of that tile. The fruit does not respawn. Scoring, collected counts and fright behaviour apply as normal.
- **State:** a per-tile countdown (u16 per item tile) in a second tagged trailer of `SimState`. Mode 2 only.
- **Ruleset:** a new field `item_respawn_ticks` (0 = off). Adding it to `Ruleset.to_bytes()` changes every ruleset checksum, so it must come with **`Ruleset.FORMAT` 2 and `SIM_VERSION` 4**, its own golden file, and the same version rules as §4.2. Version 3 replays (respawn off) stay valid.
- **Tuning input:** the 3.2/3.3 measurements: time until the maze is empty, and the items per player per second.
- **Phase 3 rule:** mode 2 must not contain respawn code, flags or dormant fields. The extension starts only after separate approval.

---

## 6. UI design

The existing visual identity stays: `UiTheme` controls, `Palette` (one colour per pac slot, gold highlights), fonts, portrait and landscape layouts, safe areas, D-pad and Back on every screen.

### 6.1 Arena setup (main menu → "Arena vs AI")
```
 ┌──────────────────────────────┐
 │          ARENA vs AI         │
 │                              │
 │  Map        [ Large · 3:00 ] │  ← Large · 3:00 (default) / Small · classic rules
 │  Difficulty [   Normal     ] │  ← existing choice
 │  AI         [ 1 2 3 4 5 6 7 ]│  ← existing choice, default 7
 │                              │
 │  3 minutes · highest score   │  ← rule summary, changes with the map:
 │  ties: most items collected  │    Small: "ends when the maze is empty or at 3:00"
 │                              │
 │        [   START   ]         │
 │        [   Back    ]         │
 └──────────────────────────────┘
```
- The choice persists in `GameSettings.arena_map` (default Large for new and upgraded installs).
- **Small** starts exactly the 0.2.2 Arena: mode 1, `test:arena_8p`, the 0.2.2 HUD and results screen (D7).

### 6.2 In-game timer, live leaderboard and minimap (Large only)
Portrait (play area between the HUD bar and the D-pad; the maze scrolls under the overlays):
```
 ┌──────────────────────────────┐
 │ SCORE 1 240   TIME 2:14  ⏸   │  ← existing HUD bar
 ├──────────────────────────────┤
 │┌────────────┐     ┌────────┐ │
 ││1  AI 3 1320│     │▓░░░░▓▓░│ │  ← minimap, top-right (§6.5)
 ││2= You 1240 │     │░●░░▓░░░│ │    whole map; dots = pacs;
 ││2= AI 5 1240│     │▓░░[◉]░▓│ │    ◉ = you (gold ring); [ ] = camera frame
 │└────────────┘     └────────┘ │
 │      ·  ·  ·  ·  ·  ·  ·     │
 │      ·  maze, camera follow  │  ← human pac kept near the centre (§6.4)
 │      ·  ·  ·  ◉  ·  ·  ·     │
 │                              │
 │           [ D-pad ]          │
 └──────────────────────────────┘
```
- **Leaderboard:** top 3 + you, semi-transparent, top-left of the play area. Your row is gold, with a colour square per slot and shared ranks shown as "2=". It is display-only, like the minimap; the rev. 2 "tap to collapse" is dropped so that no overlay takes touches.
- **Landscape:** the leaderboard and the minimap sit in the side HUD column under TIME. They do not cover the maze, and the column has room for both (§6.5).
- **Timer:** `m:ss` rounded up (3:00 at the start, 0:00 only at the end).
  - Last 10 s: gold, a pulse once per second, and a short tick sound (respects the sound setting).
  - At 0: a "TIME!" banner for 1.5 s, then the results.
- **Refresh:** the leaderboard updates at most 4 × per second, and only when the order or a shown value changes. Text caching as in the current HUD. The minimap dots update every frame (§6.5).

### 6.3 Match results (Large)
```
 ┌──────────────────────────────┐
 │          MATCH OVER          │
 │     You placed 2nd= of 8     │  ← gold
 │                              │
 │  #   Player   Score   Items  │
 │  1   AI 3     1 320    112   │
 │  2=  You      1 240    118   │  ← highlighted
 │  2=  AI 5     1 240    118   │
 │  4   AI 1     1 100     97   │
 │  …                            │
 │  Ghosts 3 · Rivals 1 · Deaths 2   (your stats; not used for ranking)
 │  Normal · Large · 3:00 · Replay saved
 │  [ Play again ]  [ Main menu ]│
 └──────────────────────────────┘
```
- Built from `ranks()`, so offline and server results agree.
- Lines wrap on narrow screens (as in the 0.2.2 perf screen).

### 6.4 Camera follow (Large only, presentation-side)
**When:** `setup.level_ref` is the Large map **and** the map at the reference cell (§2.1) overflows the play area on at least one axis. Axes that fit stay fixed and centred. Classic and the Small Arena never create the camera.

**Structure:**
- `GameView` keeps one world node holding the maze texture, items, actors and world effects.
- The camera is a plain **offset of that node** inside a clipping play-area control, set by a new `ViewCamera` (`src/view/view_camera.gd`). `ViewCamera` is a pure-math class: target, smoothing, clamp and wrap handling.
- No `Camera2D` is used, because it would move the HUD and overlays too. Screen-space UI (HUD, leaderboard, minimap, D-pad, swipe ripple, overlays) does not move.
- The play-area size on each axis is `min(map size, available size)`, so with the clamp below the clip rectangle **only ever contains map**.

**Target:** the human pac's **interpolated draw position**, the same value `ActorsLayer` draws, with wrap handling as in `Interp`. Nothing is read from or written to the simulation beyond what the renderer already reads.

**Smoothing:** each frame, `cam += (target − cam) × (1 − e^(−Δt / τ))` per active axis.
- τ = 0.12 s. At full pac speed (≈ 9.7 tiles/s) the steady lag is ≈ 1.2 tiles, which keeps the pac "approximately centred". The design limit is ≤ 1.5 tiles from the centre in straight runs, away from clamped edges.
- No smoothing on the first frame of a match, after a rotation or resize, or after resuming. The camera snaps to the clamped target.
- **Pixel snapping:** the final offset is rounded to whole physical pixels (`round(offset × scale) / scale`), so pellets and walls do not shimmer while scrolling.

**Clamp:** per active axis, the camera centre is clamped to `[view/2, map − view/2]`. The clamp is applied **after** smoothing on every frame, so no frame can show outside the map. Near any of the four map edges the pac moves off-centre towards that edge, which is expected.

**Tunnels and map edges:**
- A tunnel wrap makes the target jump to the opposite side (a jump of more than half the map on an axis).
- The camera does not pan the long way across the map. Because tunnels are on the map edges, the camera is already clamped to that edge before the wrap. After the wrap it moves to the opposite clamped edge with a **short ease, 0.15 s**, clamped every frame. Before and after, the actor is drawn unwrapped and clipped at the play-area edge, which is the map edge there.
- If the map does not overflow on the tunnel's axis (landscape x), nothing moves.
- The same rule applies to vertical tunnels if a future map has them.

**Death and respawn:** while the human is dead, the camera holds at the death position. On respawn it eases to the spawn (τ = 0.12 s; a cut if the distance is more than one screen, after a 0.2 s fade to avoid a long sweep).

**Pause, background, READY:** the camera does not move while paused (no `_process` delta applied). On resume it snaps. During READY it is centred on the human's spawn.

**Not affected:** swipe and D-pad input are direction-based and independent of the camera. The touch-to-direction mapping does not change.

### 6.5 Minimap (Large only, informational)
**Shown** whenever the camera is active (§6.4); hidden otherwise. It is never shown in Classic or the Small Arena.

**Content:**
- The whole map: walls in the maze colour, corridors dark, tunnels marked by gaps in the border. It is pre-rendered **once per level** into a small texture.
- One dot per **alive** pac in its slot colour (the human: larger, with a gold ring and drawn last); dead pacs are hidden until they respawn.
- The camera frame as a thin outline.
- Ghosts, pellets and the fruit are **not shown** (opponents = the other pacs; this keeps it readable). Showing ghosts could be added later as an option.

**Size** (minimap tile = `max(4 canvas, ceil(4 physical px / stretch scale))`, capped by the space):

| | Portrait | Landscape (side column) |
|---|---|---|
| Canvas units per tile | 4 → 116 × 148 | 7 → 203 × 259 |
| Physical, 720 × 1600 | 116 × 148 px (4 px per tile) | 114 × 146 px (≈ 4 px per tile) |
| Physical, Xiaomi | 197 × 251 px | 193 × 247 px |
| Dots (canvas) | pacs 10, you 14 + ring | pacs 14, you 20 + ring |

The minimap is inset 8 canvas units from the play area's top-right corner in portrait; in landscape it sits in the HUD column.

**Never in the way:**
- In portrait the minimap is drawn over the maze. When the human pac, or a ghost within 3 tiles of it, is drawn under the minimap rectangle, the minimap fades to 30 % opacity (0.2 s), so play stays visible near the clamped top-right corner.
- It never overlaps the HUD bar, the leaderboard or the D-pad (layout rule plus a UI flow check).

**No interaction (D10):**
- `mouse_filter = IGNORE` on the minimap and the leaderboard.
- **Swipes that start inside the minimap rectangle are discarded** by the swipe recogniser, so touching the minimap neither steers nor moves the camera. The D-pad does not overlap it, so D-pad input is unaffected.
- A test injects taps and swipes on the minimap and checks: no direction pushed, the camera unchanged, no ripple.

**Cost:** one static texture, plus ≤ 8 dots and one rectangle drawn per frame (`_draw`). No per-frame allocation, and nothing for hidden or dead pacs.

### 6.6 Presentation boundary (D10)
- The camera and the minimap **only read** what the renderer already reads (`sim.level`, actor positions via `Interp`, `alive`, slot). They **never write** to `Simulation`, `SimState`, `GameSession` input, or any RNG, and they never call `state.rng`.
- They have no effect on tick timing (`GameSession.advance` runs before them), collision detection, simulation coordinates, state hashes or replays.
- **Enforced by tests (§7.2, 3.4b):**
  - the same seed and inputs with the camera on, the camera off, and at different screen sizes give identical per-tick hashes;
  - replays recorded with the camera verify;
  - a source check forbids `src/view/view_camera.gd` and `src/ui/minimap.gd` from referencing `rng`, `step(`, `push_dir`, `set_held` or any `SimState` setter.

---

## 7. Testing strategy and acceptance criteria

### 7.1 Compatibility gate (every subphase that touches `src/core`)
| Check | Pass |
|---|---|
| `sim_v2.json`, 5 scenarios, `sim_version` 2 configs | identical final hash, tick chain and checkpoints; the file is not regenerated |
| The same 5 scenarios stamped `sim_version` 3 | identical state hashes to the v2 file |
| `sim_v3.json` (mode 2) | identical on x86-64, ARM64, 32-bit ARM and the Xiaomi device test screen |
| 0.2.2 replay fixtures (Classic, Small Arena) | verify ok |
| Mode 2 replay against a verifier at v2 rules (a test double with `SIM_VERSION` 2 checks) | `sim_version_mismatch` |
| Handcrafted (v2, mode 2) replay and ticket in the new build | rejected: `mode_not_in_version` |
| Unknown mode 7 | rejected: `unknown_mode` (no FFA fallback) |
| `SimState.serialize()` for modes 0 and 1 over 5 400 ticks | byte-identical to the 3.0 baseline (no trailer) |
| Invariant fuzz, 1 000 seeds | 0 failures, 550 800 ticks, as the baseline; plus 1 000 seeds of mode 2 with 0 failures |
| Full suite | all existing tests pass unchanged, except where a test hard-codes `SIM_VERSION` 2 (`ticket_test` byte layout, the `replay_test` mismatch case). Those are updated to the version constant, listed in the 3.1 report, and keep their meaning |

### 7.2 Per subphase
**3.0 Baseline freeze**
- Record goldens, fuzz totals, the test count (98) and the UI checks (30 headless / 31 Xvfb) in `results/phase3/baseline.json`.
- Store the 0.2.2 replay fixtures.
- **Accept:** reproducible; committed.

**3.1 Mode 2 + `SIM_VERSION` 3 in the simulation**
| Test | Accept |
|---|---|
| `test_timed_mode_runs_exactly_180_seconds` | 5 400 steps, `state.tick == 5400`, `END_TIME`, every difficulty |
| `test_timed_mode_continues_on_empty_maze` | a small test maze emptied around tick 300 runs to 5 400; no reload; `items_left` stays 0; the fruit at most twice |
| `test_timed_ranking_score_then_items` | constructed states: score decides; equal score → items decide; both equal → the same rank, next rank skipped, display by slot; no other field influences the rank (deaths varied in the test) |
| `test_items_collected_pellets_and_power_only` | counts pellets and orbs, not the fruit, ghosts or rivals; per pac; survives serialize/restore |
| `test_small_arena_identical_to_phase_2_2` | mode 1: v2 goldens plus a 0.2.2 bot match (game bots, 1 + 7, each difficulty) give the same hashes as recorded in 3.0 |
| `test_difficulty_presets_for_mode_2` | `Difficulty.ruleset(2, d)` equals `ruleset(1, d)` byte for byte; `identify` works |
| `test_version_rules` | the full §4.2 table |
| replay round-trip and tamper for mode 2 | ok / rejected |
| **Gate** | all of §7.1 |

**3.2 Large map**
| Test | Accept |
|---|---|
| Layout validation | every rule in §2.2 |
| Tile scale (UI flow) at 1220 × 2712 and 720 × 1600, portrait and landscape, with and without the D-pad | the Large tile size equals Classic's reference cell on the same screen (never smaller); the camera axes on/off as in §2.1 |
| **Readability review** | every row of §2.4, on the Xiaomi and at 720 × 1600. A device build for this needs your approval at that point (no APK without it). **Tile or collectible failure → switch to the 27 × 33 fallback and repeat** |
| Clear-time measurement | 10 seeds × {1 + 1, 1 + 3, 1 + 7} × 3 difficulties. Reported, as input for §5 |

**3.3 AI on the large map**
| Test | Accept |
|---|---|
| Stuck scan, 9 `large_timed` configs × 30 min | 0 frozen / circling / housed episodes; 0 recoveries needed |
| Roaming after the maze is empty | every bot visits ≥ 20 distinct tiles per 10 s; `NavMonitor` stays clean, with no relaxed thresholds |
| Existing `npc_navigation_test` and old-maze scans | unchanged, all pass (modes 0 and 1 bots are untouched) |
| Full 1 + 7 matches per difficulty | 5 400 ticks; every bot scores > 0; the replay verifies |
| Difficulty ordering | 200 matches 1 Hard vs 1 Easy: Hard ranks first in ≥ 60 % |

**3.4 Session, timer and live leaderboard**
| Test | Accept |
|---|---|
| `seconds_left` | 3:00 shown at the start, counts down, 0 at the end; frozen while paused and in the background |
| Frame-rate independence (existing test, also run for mode 2) | identical hashes at 60 / 30 / 144-90 Hz and with jittery frames |
| Leaderboard | equals `ranks()` every tick of a 1 + 7 match; shared ranks shown; ≤ 4 updates per second |
| Perf (build host, then device in 3.7) | `large_timed` 1 + 7 frame-rate run added to the Performance test; the existing Arena run kept unchanged |

**3.4b Camera follow and minimap** (presentation only; headless and Xvfb tests drive the real `GameScreen`)
| Test | Accept |
|---|---|
| `view_camera_test`: clamp | for random targets, including every map corner and edge: the camera rectangle stays inside the map rectangle on every frame, at both screen sizes and orientations |
| Four-edge drive (UI flow) | the human pac is driven by scripted input to each map edge and all four corners. Every frame: (a) the camera is inside the map (0 frames outside); (b) the pac is fully inside the play area; (c) screenshots at each corner show no background outside the maze |
| Centering | straight runs away from edges: pac ≤ 1.5 tiles from the play-area centre on the followed axes; snaps on start, resume and rotation |
| Smoothness | constant-speed run at 60 Hz: per-frame camera step varies ≤ 0.5 canvas units (σ), no step against the motion direction; the same at 90/120/144 Hz and with jittery frames (no stutter from tick parity, using the interpolated target) |
| Tunnels | the pac passes each tunnel both ways: no frame outside the map; the camera reaches the opposite clamped edge within 0.15 s ± 1 frame; the pac is visible within 1 frame after the wrap; no long pan across the map |
| Death / respawn | the camera holds while dead; the move to the spawn completes ≤ 0.4 s; never outside the map |
| Minimap content | dot positions = pac tiles (± 1 minimap tile) for all alive pacs every frame of a 1 + 7 match; dead pacs hidden; the human ring always on top; camera frame = the visible rectangle |
| Minimap readability at 720 × 1600 (exact-resolution screenshots, scale 1.0) | ≥ 4 physical px per tile; dots ≥ 10 px (you ≥ 14 px + ring); 8 slot colours distinguishable against walls and corridors (contrast ratio ≥ 3:1 for each dot colour against both); no overlap with the HUD, the leaderboard or the D-pad; fades when the human is under it |
| Minimap is inert | taps and swipes injected on the minimap (and the leaderboard): no direction pushed, `inputs_applied` unchanged, the camera unchanged, no ripple, no mouse clicks |
| **Presentation boundary** | the same seed and inputs with the camera on vs off, and at 1220 × 2712 vs 720 × 1600 vs landscape: identical hash at every tick; a replay recorded with the camera verifies; the source check of §6.6 passes |
| Classic and Small Arena unchanged | no camera node and no minimap exist; the view position and size equal the 0.2.2 `fit()` result; screenshots identical to the 0.2.2 shots (Classic 04–13, Small Arena 11–12) at the same resolution |
| Perf on the build host | the Large 1 + 7 frame-rate run with the camera active: no frame-time regression against the Small Arena run beyond 10 % (host is llvmpipe; the device decides) |

**3.5 Setup and results screens**
| Test | Accept |
|---|---|
| UI flow: setup | Map / difficulty / AI selectable by touch and D-pad; settings persist; Back works |
| UI flow: Large results | rank, score and items for all players; ties shown as "n="; Play again, Main menu and Back work |
| UI flow: Small | starts mode 1 on `test:arena_8p`; HUD and results identical to 0.2.2 (screenshot comparison against the 0.2.2 shots 11 and 12) |
| Classic UI checks | unchanged and passing |

**3.6 Server and backend sync (no deploy)**
| Test | Accept |
|---|---|
| Go `matchcfg` | v3 round-trip; mode 2 with v2 rejected; unknown modes rejected |
| Interop fixtures | v3 ticket (mode 1 and mode 2) parses in GDScript; the v2 fixture is rejected by the new client |
| Headless server match, mode 2, 8 bots | 5 400 ticks; result ordered by `ranks()` |
| Fleet | a v2 server is never allocated for a v3 ticket (existing filter, new test case) |

**3.7 Verification, report, device run** (APK only after your approval)
| Test | Accept |
|---|---|
| Performance test on the Xiaomi, `large_timed` 1 + 7, camera follow active (portrait) | ≥ 57 FPS average, P95 ≤ 20 ms, ≤ 0.5 % frames over 25 ms; input pipeline OK, 0 mouse clicks. The probe adds camera metrics: frames outside the map (must be 0), step σ (≤ 0.5 canvas units), max distance from the centre on straight runs (≤ 1.5 tiles) |
| Camera feel on the Xiaomi (checklist) | you judge: smooth follow, no shimmer of pellets or walls, no jumps except the tunnel ease, edges and corners show no empty space, tunnels in both directions, portrait and landscape |
| Minimap on the Xiaomi (checklist) | readable at a glance; touching it does nothing; it fades when you are under it |
| Small Arena and Classic runs on the Xiaomi | as in 0.2.2: fixed camera, no minimap, same frame rate |
| Device golden tests (both files) | identical |
| 180 s match on the device | timer within 1 s of a stopwatch |
| 20–30 min stability (checklist §6) with `large_timed` | no crash; memory stable |
| Everything in §7.1 and the full suite, fuzz, UI flow, scans | pass |

### 7.3 Long-running checks
- `stuck_scan`: adds the 9 `large_timed` configs (1 min each in CI, 30 min each per milestone).
- 180 s soak: 500 bot matches per difficulty, each ending at exactly 5 400 ticks with a verifying replay.

---

## 8. Technical implementation breakdown (files)

| Area | File | Change |
|---|---|---|
| Version | `src/core/version.gd` | `SIM_VERSION = 3`, `SUPPORTED`, `modes_for()` |
| Rules | `src/core/rules/match_config.gd` | `MODE_ARENA_TIMED := 2` |
| Rules | `src/core/rules/ruleset.gd` | none (no respawn field in Phase 3) |
| Modes | `src/core/sim/game_mode.gd`, `modes.gd` | `on_item_collected` hook (no-op by default), `ranks()`; new `ArenaTimedMode`; `create()` returns `null` for unknown ids |
| Core | `src/core/sim/simulation.gd` | hook call in `_pickup()`; reject a null mode |
| State | `src/core/state/sim_state.gd` | `items_collected` + tagged trailer (§3.4) |
| Replay / tickets | `src/core/io/replay_verifier.gd`, `src/net/match_ticket.gd` | version and mode rules of §4.2 |
| Levels | `src/levelgen/arena_mazes.gd` (new), `level_catalog.gd` | `arena:large_v1` |
| Session | `src/game/game_setup.gd`, `game_session.gd`, `game_settings.gd` | `GameSetup.arena_large()`; `arena()` unchanged; `seconds_left()` / ranks for mode 2; `arena_map` setting |
| UI | `src/ui/main_menu.gd`, `hud.gd`, `leaderboard.gd` (new), `game_screen.gd` (`_layout()`: Large play area, camera and minimap placement), `overlay.gd`, `perf_test.gd` | §6; the Classic and Small paths unchanged |
| View | `src/view/view_camera.gd` (new), `game_view.gd` | `ViewCamera` (pure math: smoothing, clamp, wrap ease, pixel snap); `GameView` gets a world node + clip and a `camera_enabled` path, Large only; `fit()` kept unchanged for Classic and Small Arena. `maze_layer`, `items_layer`, `actors_layer`, `fx_layer`, `interp`: expected none (world space is unchanged) |
| Minimap | `src/ui/minimap.gd` (new) | static map texture per level, dots and camera frame, fade, `mouse_filter = IGNORE` |
| Input | `src/input/` swipe recogniser, `game_screen.gd` | discard swipes that start inside the minimap rectangle; no other input change |
| Perf probe | `src/diagnostics/perf_probe.gd`, `perf_test.gd` | camera metrics (frames outside the map, step σ, distance from the centre) for the Large run |
| AI | `src/ai/bots/simple_bot.gd`, `tools/ai/stuck_scan.gd`, `src/ai/nav_monitor.gd` | mode-2-only roaming; new scan configs |
| Diagnostics | `src/diagnostics/determinism_suite.gd`, `device_test_runner.gd`, `tests/determinism/golden_test.gd` | run both golden files |
| Server | `src/server/server_match.gd`, `match_host.gd` | mode 2 and version rules |
| Backend | `nakama/internal/matchcfg/*`, `fleet` tests, `testdata` | §4.6 |
| Tests | new: `arena_timed_test.gd`, `version_compat_test.gd`, `view_camera_test.gd`, `presentation_boundary_test.gd`, `tests/fixtures/replays/*`, UI flow camera/minimap section; extended: `level_catalog_test`, `npc_navigation_test`, `game_session_test`, `golden_test`, `replay_test`, `ticket_test`, `server_test`, UI flow | §7 |
| Docs | `03-game-design.md`, `05-multiplayer-architecture.md`, `09-testing-strategy.md`, `phase3-report.md` (new), device checklist | rules, versions, test rows |

**Not changed:** simulation coordinates and every `src/core` file for the camera and minimap; movement, collisions, `GhostBrain`, scoring values, cornering and turn buffer, `Ruleset` bytes, the replay/ticket formats, `PROTOCOL_VERSION`, `GEN_VERSION`, `ArenaFfaMode`, `test:arena_8p`, Classic.

---

## 9. Architecture impact

| Area | Impact | Notes |
|---|---|---|
| Simulation core | low, additive | new mode, one hook call, one optional state trailer, unknown-mode rejection |
| Determinism | none for modes 0 and 1; new goldens for mode 2 | §4.4 proves it twice (v2- and v3-stamped runs) |
| Versioning | medium (process) | first multi-version build: `SUPPORTED = [2, 3]`; both golden files on every platform |
| Replay / ticket formats | none | only the version value |
| Backend | low | constant, validation, fixtures; no deploy |
| Rendering | medium | Large only: the world node moves under a clip, and the maze texture grows to the map at the reference cell (≈ 1 650 × 2 100 physical px on the Xiaomi portrait; well under the 4 096 limit). About 3× the items. Classic and Small Arena keep today's path |
| Camera / minimap | low (isolated) | presentation-only; new files, read-only access; boundary enforced by tests (§6.6) |
| UI | medium | two new controls (leaderboard, minimap), two screens reworked, Large play-area layout (Large only) |
| AI | low | mode-2-only roaming |
| Android | none expected | same export, permissions, ABIs |

---

## 10. Risks and dependencies

| # | Risk | Likelihood / impact | Mitigation |
|---|---|---|---|
| R1 | Ranking is decided early because the maze empties (D2 + D3) | certain / medium (gameplay) | Accepted for Phase 3; measured in 3.2/3.3; §5 ready for a later decision |
| R2 | The new state trailer changes mode 0/1 bytes by accident | medium / high | Trailer only when non-empty; byte-identical test; v2- and v3-stamped golden runs |
| R3 | The `SIM_VERSION` bump breaks tests or tools that assume one version | certain / low | §7.1 lists the affected tests; the golden test and device runner loop over both files |
| R4 | An old client runs mode 2 as FFA | very low after §4.3 / high | v3 stamping + old builds' strict version checks + (v2, mode 2) rejection + unknown-mode rejection; tests in §7.1 |
| R5 | The 5 400-step end copies FFA's 5 401-step behaviour | medium / low | Explicit test; FFA documented and unchanged |
| R6 | Bots on the new map (pockets, tunnels, the empty phase) | medium / medium | No dead ends; 9 scan configs × 30 min; roaming; stuck recovery kept |
| R7 | Readability on 720 × 1600 | low (Classic tile scale) / medium | §2.4 review in 3.2; fallback 27 × 33 |
| R13 | Camera stutter or shimmer on Android (frame pacing vs 30 Hz ticks, sub-pixel scrolling) | medium / high (feel) | target = interpolated position; exponential smoothing; physical-pixel snapping; smoothness tests at several frame rates; device perf metrics and checklist |
| R14 | Showing outside the map at edges, corners or tunnels, or a disorienting pan after a wrap | medium / medium | clamp after smoothing on every frame; play area capped at the map size; the tunnel ease rule; four-edge and tunnel tests |
| R15 | Minimap covering play or catching touches | medium / medium | top-right placement, fade when the human is under it, display-only, swipe start in the minimap discarded; inert test |
| R16 | Camera code leaking into the simulation (determinism) | low / high | read-only design; hashes camera on vs off and across screen sizes; source check |
| R17 | Less of the maze visible (≈ 21 × 32 tiles of 29 × 37 in portrait) makes threats harder to see | medium / medium | look-ahead ≥ 8 tiles (§2.4); the minimap; the device review; fallback 27 × 33 reduces scrolling |
| R8 | Frame rate with 8 pacs + 4 ghosts and about 550 items | low–medium / high | Perf run in 3.4 (host) and 3.7 (device) |
| R9 | Small Arena drifts from 0.2.2 | low / medium | Mode 1 code untouched; dedicated hash and screenshot tests |
| R10 | Long test times with 180 s matches | certain / low | Test-only ruleset overrides for UI and session tests; full length only in soaks and scans |
| R11 | Spawn position decides matches | medium / medium | Fairness checks (§2.2) |
| R12 | Client / backend drift | low / medium | 3.6 on the same branch; fixtures; README sync |

Dependencies:
- Your approval to implement; your ASCII map review in 3.2.
- Approval for any device build (3.2 readability, 3.7).
- The Xiaomi and a 720 × 1600 profile.
- CI is still blocked by billing; everything runs locally.

---

## 11. Implementation order and estimate

| Step | Content | Depends on | Estimate* |
|---|---|---|---|
| 3.0 | Baseline freeze, 0.2.2 replay fixtures | – | 0.5 day |
| 3.1 | Mode 2, `SIM_VERSION` 3, version rules, `sim_v3.json` | 3.0 | 2–2.5 days |
| 3.2 | Map: ASCII review → validation → tile scale and readability (Xiaomi, 720 × 1600) → fallback if needed → clear-time measurement | 3.1 | 2–3 days |
| 3.3 | AI roaming, scans | 3.2 | 1–2 days |
| 3.4 | Session, timer, live leaderboard, perf run | 3.1, 3.2 | 2 days |
| 3.4b | Camera follow, minimap, input exclusion, presentation-boundary and edge/tunnel tests, camera perf metrics | 3.2, 3.4 | 2–3 days |
| 3.5 | Setup and results screens, UI flow, Classic and Small path regression (no camera, no minimap) | 3.4b | 1.5–2 days |
| 3.6 | Server and backend sync, fixtures (no deploy) | 3.1 | 0.5–1 day |
| 3.7 | Full verification, report, APK and device checklist **after approval** | all | 1 day + device time |

\*One developer; indicative only.

Each step ends with:
- the compatibility gate (§7.1);
- a commit on `ccr-164bdcad-2r3scs`;
- a note in the Phase 3 report.

No merge into main and no deploy. Item respawn (§5) is not part of this plan.

---

## 12. Changes

**Revision 3 (camera follow and minimap):**
- D4 clarified: "no scrolling" means the map is not shrunk to fit one screen. The Large map uses Classic's tile scale, and camera follow is on wherever it then overflows (§2.1). The tile-size table was recomputed with the real stretch canvas (both phones share a 720 × 1600 portrait canvas).
- D10 added: camera follow (§6.4), minimap (§6.5) and the presentation boundary (§6.6), Large Arena only.
- Readability review (§2.4): tiles and collectibles on the Xiaomi, HUD and touch overlap, minimap at 720 × 1600, look-ahead.
- Tests (3.4b, 3.7): clamping at all four edges and corners, tunnels and map edges, smoothness, minimap content, readability and inertness, the camera on/off hash identity, Classic and Small unchanged, Android perf and camera metrics.
- The live leaderboard is display-only (the rev. 2 tap-to-collapse is dropped), so no overlay takes touches.
- New risks R13–R17; step 3.4b added (+2–3 days).

**Revision 2 (final decisions):**
- §0 now records the final decisions (D1–D9); the open options and questions were removed.
- Item respawn moved to §5 as a future extension with its own versioning plan (`SIM_VERSION` 4, `Ruleset.FORMAT` 2); no switch or dormant field in Phase 3.
- `SIM_VERSION` 3 adopted, with a migration and replay-compatibility section (§4).
- Ranking: exact ties share a rank; no third criterion.
- Map: readability criteria and device validation spelled out; 27 × 33 only as a fallback, with its own ref.
- Small Arena: explicitly Phase 2.2-exact (mode, bots, HUD, results), with dedicated tests.
