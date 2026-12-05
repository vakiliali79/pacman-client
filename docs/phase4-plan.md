# Phase 4 plan: Advanced Enemy and Player AI

Status: **Complete** (build 0.4.1; see `phase4-report.md`). Approved with changes (P4 rejected). Decisions: P1, P2, P3, P5 and P6 approved; **P4 rejected: Classic keeps its existing ghost AI and gameplay in every version; the new tiers apply to the Arena modes (1, 2) only**; P7 deferred.

Implementation notes:
- The ghost tier is in the ruleset (format 2) only for v4+ Arena configs; `MatchConfig` keeps it consistent with (mode, version), and the verifier rejects a tier in a v2/v3 or Classic ruleset, or its absence in a v4 Arena one.
- 4.1: pathing services built (`src/ai/pathing/`); Large map cold field about 0.5 ms headless, cached per level.
- 4.2: tier 1 = shortest-path steering with Stalker, Ambusher, Flanker and Drifter (by ghost id). Warden and Tracker are not built: they are gated by level index, and the Arena modes never advance levels. Measured headless, Large map, 8 pacs + 6 ghosts: ghost AI about 40 µs per tick (tier 0: 6 µs). `golden/sim_v4.json` was provisional until 4.8 and is frozen with 0.4.0 (unchanged by the 4.8 speedups).
- 4.3: utility targeting with hysteresis (3 s lock, switch margin 4 tiles, leader bonus, spread cost) in a v4-only `SimState` trailer (tag 2: per-ghost target and lock tick). Pressure scan (8 pacs, 6 ghosts, Large map, 2 seeds): no pac above ⌈6/2⌉ hunters for more than 3.0 s (exit criterion 10 s). In v4 Arena an ACTIVE ghost is drawn in the frightened look while *the player* is Charged. Phase 3 bot-behaviour tests (`large_arena_ai_test`) and the legacy fright rule test are pinned to v3, where the frozen reference bot and global fright live.
- 4.4: tier 2 pincers (closest hunter chases, others take distinct escape junctions away from it; re-planned at every decision, no extra state; pairs not penalised by the spread cost). Measurement against the reference bot found that path steering really reaches the scatter corners, which left tier 1 *weaker* than tier 0 (5.0 vs 8.5 kills/min). Fixes: during scatter a ghost still hunts a pac within 6 tiles, and the Drifter closes the corridor behind the pac instead of retreating. Result at equal (Normal) ghost speeds, Large map, 4 reference bots, 60 seeds × 60 s: tier 0 8.7, tier 1 9.8, tier 2 13.0 kills/min. The statistical gate moves to the 4.7 tournament harness.
- 4.5: `UtilityBot` + `BotProfile` (Easy, Normal, Hard, Expert × Balanced, Glutton, Coward, Predator). One safe-region BFS per decision (arrival-time comparison against a danger field from killer ghosts and Charged rivals, shared per simulation), goals by utility (pellets, orbs with power play, fruit, prey weighted by points), escape by best slack when boxed in, and SimpleBot's navigation safeguards. Head-to-head against the reference bot at equal difficulty (2 v 2, 8 seeds): Large map ahead at every skill (Hard and Expert by about 35–45 % score); Small Arena (mode 1) ahead at Hard and Expert (top scorer 8/8). Stuck scan with `--utility` (29 configs incl. Expert, 1 min each): 0 episodes, 0 recoveries (`results/phase4/stuck_scan_utility_1min.json`). The game still uses SimpleBot until 4.6.
- 4.6: Arena setup has an "AI skill" row (Easy, Normal, Hard, Expert; persisted, default Normal); Difficulty still sets the ghosts. v4 Arena opponents are UtilityBots at that skill with mixed styles; the autopilot, Classic rivals (P4) and v2/v3 sessions keep SimpleBot. Arena Server backfill and disconnect takeover: Normal UtilityBot (style by slot) from v4, the Phase 3 server bot for v2/v3. Backend: `CurrentSimVersion` 4, v4 interop fixtures (v2/v3 kept), fleet version test; not deployed.
- 4.7: `tools/phase4/tournament.gd` (sharded; merged with `--report`, Bradley-Terry Elo). Results in `results/phase4/tournament.json`: Large Arena 4-way ladder 1 000 seeds, 1 v 1 duels 200 seeds × 6 pairs, Small Arena ladder 200 seeds, ghost tiers 60 seeds × 3 tiers × 2 speed settings. Profiles tuned: Easy makes more mistakes (30 %), sees ghosts only within 5 tiles; Hard and Expert use arrival-time safety, far sight, race awareness and cluster preference; Expert plans 40 tiles with no flat margin. Every profile needs a real gap to step toward a ghost within 4 tiles (arriving first is not enough head-on). Measured against the exit criteria:
  - Ordering, Large ladder Elo: Easy 1364 < Normal 1497 < Hard 1560 < Expert 1578 (met). Duel Elo: Easy 1258 < Normal 1499 < Hard 1619 ≈ Expert 1624 (Hard vs Expert 50/50). Small Arena: not ordered (Hard 1441 below Easy 1461 and Normal 1496; Expert top at 1602). That map is a short pellet race in which the extra caution does not pay.
  - Expert beats Normal ≥ 80 %: **not met**. Measured 68.5 % in duels and 61.9 % in the 4-way ladder (pairwise by final score). The earlier Expert reached 75 % in a duel pilot, but only by stepping into ghosts' paths; the trap fix took that away.
  - Tier 2 hardest: **met only with the presets' speeds** (kills per bot-minute 0.29 / 0.34 / 0.65 for tiers 0 / 1 / 2). At equal ghost speeds the three tiers kill UtilityBots at the same rate (0.32–0.34), whereas against the reference bot the gap was clear (4.4). The new bot avoids ghosts well enough that tactics alone do not separate the tiers.
  - Stuck scan `--utility` rerun on the tuned profiles: 0 episodes in 29 configs.
- 4.7b (after review): one focused tuning iteration. Results and revised-target proposals are in `docs/phase4-report.md`. Duel target met (Expert beats Normal 81%); Large ladder ordered; tier 2 cut-offs (+22% kills at equal speeds; v4 golden re-frozen with 0.4.1); Small Arena ordering not met.
- Relative fright (P3) needs no new state fields: a v4 Arena ghost stays ACTIVE when a power orb is eaten, flees (at fright speed) only from nearby Charged pacs, is eaten by any Charged pac it touches, and still kills uncharged pacs.

Sources:
- roadmap Phase 4 (`08-roadmap.md`);
- AI design (`07-ai-architecture.md`, approved);
- game design (`03-game-design.md`);
- the Phase 3 code as built (0.3.0-phase3).

## 1. Starting point (as built)

| Area | Today | Where it runs |
|---|---|---|
| Ghost AI | `GhostBrain`, **tier 0**: at each tile centre, the neighbour closest in straight line to the target. Scatter = corner by ghost id; chase = nearest alive pac without power. Frightened = random choice from the sim RNG | **Inside the simulation.** Changing it changes state hashes |
| Fright | **Global:** any pac eating an orb frightens every ghost for everyone. The design (§3.1) wants fright relative to Charged pacs | Simulation rule |
| Pac bots | `SimpleBot` (~400 lines): BFS greedy forage, ghost danger radius, mistake %, Hard hunts rivals when powered (Large only), stuck recovery, mode 2 roaming. Difficulty = 3 skill presets | **Outside the simulation.** Bot inputs are recorded in replays, so bot changes never break replay verification |
| Pathing | `GridBfs` (per-call BFS) | — |
| Modes | Classic (0), Small Arena FFA (1), Large Arena (2). "Arena vs AI" already gives 1 + 1–7 bots, so the roadmap's Skirmish exists in practice | — |
| Golden files | `sim_v2.json` (scenarios with reference bots), `sim_v3.json` (`timed8_bots` uses `SimpleBot`) | — |

## 2. Decisions needing approval before 4.0

| # | Decision | Proposal | Why |
|---|---|---|---|
| **P1** | Versioning of ghost AI | Ghost tiers and personalities only in **`SIM_VERSION` 4**. The current `GhostBrain` is frozen as the legacy path for v2 and v3: `SUPPORTED` = [2, 3, 4]; v2/v3 replays and goldens verify unchanged; new matches record v4. Backend `CurrentSimVersion` → 4 in a later sync step (not deployed) | Same pattern as Phase 3. Keeps the confirmed v2/v3 compatibility rules intact |
| **P2** | AI configuration in the ruleset | Add `ghost_tier` and a personality list to `Ruleset`. This changes the ruleset bytes, so **`Ruleset.FORMAT` 2**, allowed only with v4. Difficulty presets set them (proposal: Easy tier 0, Normal tier 1, Hard tier 2) | Difficulty stays data, as the AI design requires; the replay carries it |
| **P3** | Fright relative to Charged pacs (design §3.1) | Ghosts flee only the Charged pac(s) and keep chasing others; in v4 Arena modes only. Classic (one pac) is unchanged by definition | A **simulation rule change** in Arena modes: changes Arena feel and scoring dynamics. Explicit approval needed |
| **P4** | Which modes get the new ghost AI | All v4 matches: Classic, Small Arena and Large Arena, by difficulty preset. Alternative: Arena only, keeping Classic at tier 0 | Phase 3 kept Classic unchanged; Phase 4 would change how Classic plays on Normal and Hard |
| **P5** | Pac bots | A new `UtilityBot` with `BotProfile` resources (Easy, Normal, Hard, Expert) and personalities. `SimpleBot` is kept as the frozen **reference bot** for goldens, stuck scans and the perf autopilot | Bot changes don't affect replays; freezing the reference keeps every existing golden and scan stable |
| **P6** | Expert difficulty | Expert as a **bot profile** (Arena setup), not a new ghost preset | Smallest UI and ruleset change |
| **P7** | Out of scope | Generator-band play-through CI: needs the Phase 3b generator, so deferred with 3b. New game modes (Team, Last Pac Standing): Phase 9 | Roadmap dependencies |

## 3. Subphases

| Step | Content | Exit |
|---|---|---|
| **4.0 Baseline and plumbing** | Phase 3 baseline hashes and perf frozen. `SIM_VERSION` 4, `Ruleset.FORMAT` 2 (P1, P2), legacy `GhostBrain` path for v2/v3. AI profiler counters (µs per module per tick). Empty `sim_v4.json` | v2/v3 goldens and replays unchanged; version table tests extended to v4 |
| **4.1 Pathing services** | `DistanceField` with a per-tick cache, `MultiSourceBFS` danger map, `JunctionGraph` from `LevelData` (tunnels included). Budget ≤ 6 BFS per tick per match | Unit tests on Classic, Small and Large maps; cost measured on the Large map with 8 pacs |
| **4.2 Ghost tier 1 and personalities** | Shortest-path steering. Stalker, Ambusher, Flanker and Drifter target functions; Warden and Tracker gated by level index (Tracker needs a per-pac trail ring buffer in sim state, v4 only). Forced reversal on scatter/chase switch | Target-function unit tests; scenario micro-mazes; v4 golden scenarios |
| **4.3 Multiplayer targeting and relative fright** | Utility target-pac selection with hysteresis (≥ 3 s lock, margin) and pressure spread. P3 relative fright | No pac hunted by more than ⌈ghosts / 2⌉ for more than N s in 8-player scans; relative-fright rule tests |
| **4.4 Ghost tier 2 (coordinator)** | Escape-junction assignment (greedy, ≤ 6 × 6), re-planned every 0.5 s or on the pac's junction change | Pincer scenarios pass; tier 2 catches the reference bot faster than tier 1 (tournament) |
| **4.5 UtilityBot and profiles** | Junction-graph utility with lookahead D, danger from arrival times, behaviour modes (Forage, Flee, Power play, Hunt, Respawn caution). Profiles Easy to Expert, plus Glutton, Coward, Predator and Balanced personalities. Mode 2 roaming and stuck recovery carried over. Same inputs a human can give | Flee / orb / pincer-avoid scenario tests; 0 stuck pacs in the existing stuck scans with the new bots |
| **4.6 Integration** | Arena setup: bot difficulty incl. Expert, mixed personalities. Arena Server backfill and disconnect takeover use profiles. Backend version sync (v4 tickets; mode rules unchanged; not deployed) | UI flow and server tests extended; interop fixtures v4 |
| **4.7 Tournament and tuning** | Harness over 1 000 seeds: every profile vs every ghost tier, Elo-style table | Ordering Easy < Normal < Hard < Expert; Expert beats Normal ≥ 80 %; tier 2 hardest |
| **4.8 Verification and device run** | Full suite, fuzz, golden tests on ARM, perf: tick ≤ 1 ms with 1 + 7 bots and 6 ghosts on the target phone; Large 1 + 7 holds 60 FPS. Manual device checklist. APK 0.4.0 | Roadmap exit criteria; measured device numbers where a device is reachable (otherwise marked "not measured", as in 3.7) |

Rough size: 9–13 working days, with 4.5 and 4.7 the largest.

## 4. Invariants (every step)
- Determinism: AI uses only sim state and the sim RNG sub-stream; nothing uses engine RNG or time.
- v2 and v3 behaviour, goldens and replays stay byte-identical.
- Bots send only human-possible inputs (no speed or rule advantage).
- No change to scoring values, map layouts, camera, minimap or the Phase 3 UI beyond the new setup options.
- No deploy; backend changes only as versioned sync, tested locally.

## 5. Risks
| Risk | Mitigation |
|---|---|
| CPU budget on the Large map (8 pacs, many BFS) | Per-tick distance-field cache, junction-only decisions, profiler counters from 4.0, perf gate in each step |
| Relative fright (P3) changes the feel and balance of Arena | Behind v4 only; tournament and score-distribution comparison against Phase 3 |
| Tuning churn | Profiles as data; tournament harness before UI exposure |
| No device attached to the build session | Manual device checklist as in 3.7; measured numbers only when a device is reachable |
