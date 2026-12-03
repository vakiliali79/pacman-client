# 07 — AI Architecture

Status: **Approved (review of 2026-12)**

## 1. Principles

* AI runs **inside the deterministic simulation** (`ai/` depends only on `core/`). The same code drives ghosts and bots offline, on the Arena Server (backfill, disconnect takeover) and in the replay verifier.
* AI decisions use only sim state and the sim's RNG sub-stream — never engine RNG or wall-clock time.
* Decisions are made at **decision points** (tile centres for ghosts, junctions for bots), not every tick → cheap.
* Difficulty is expressed as data (`GhostTier`, `BotProfile` resources), not code branches.
* Bots output **the same `InputIntent` a human would**: they cannot move faster, see through rules, or skip turn buffering.

## 2. Shared pathing services (`ai/pathing/`)

| Service | Description | Cost |
|---------|-------------|------|
| `DistanceField` | BFS distance from a tile to all tiles (tunnels included). Cached per target for the current tick. | O(N) |
| `MultiSourceBFS` | Distance from a set of sources (e.g. all ghosts) to all tiles; gives "who arrives first" danger maps. | O(N) |
| Static all-pairs table | Lazily filled `PackedInt32Array` cache of BFS rows for junction tiles only (≈ 100–250 junctions). | built on demand |
| `JunctionGraph` (from levelgen) | Nodes = junctions, edges = corridors with length + live pellet count. | O(J) |

N ≤ ~2 000 walkable tiles; one BFS ≈ 0.05–0.15 ms in typed GDScript. Budget: ≤ 6 BFS per tick per match.

## 3. Ghost AI

### 3.1 State machine (per ghost)

*Implemented in sim v2 (Phase 1) as `GhostState` modes HOUSE → LEAVING → ACTIVE ⇄ FRIGHTENED → EATEN → HOUSE; scatter vs chase is one global phase (`SimState.phase_index`) rather than a per-ghost mode, and release uses timers only. Below is the full target design.*

```
            timer/pellets                 mode timer
 IN_HOUSE ───────────────▶ LEAVING ─▶ SCATTER ◀──────────▶ CHASE
                                         │  power orb (any)  │
                                         ▼                   ▼
                                     FRIGHTENED ── eaten ──▶ EATEN (eyes) ──▶ return to house ─▶ IN_HOUSE
                                         │ timer ends
                                         └──────────▶ previous SCATTER/CHASE
```
* Scatter/chase schedule from the Ruleset (e.g. 7 s / 20 s, shrinking with level).
* Mode switches force a reversal (readable "tell" for players).
* FRIGHTENED: pseudo-random choice at junctions (sim RNG), slower speed. In multiplayer, ghosts are frightened only **relative to Charged pacs** (they flee them, still chase others).

### 3.2 Movement decision (at each tile centre)

Candidate directions = open, non-reverse (unless forced). Choose by the ghost's **tier**:

| Tier | Method | Feel |
|------|--------|------|
| 0 — Classic | Pick neighbour minimising straight-line squared distance to target tile (fixed tie order U, L, D, R). | Predictable, exploitable, nostalgic. |
| 1 — Pathing | Next step on BFS shortest path to target (from `DistanceField`). | Never "gets lost". |
| 2 — Coordinated | Tier 1 + `GhostCoordinator` assigns targets so ghosts cover distinct escape junctions of the hunted pac (pincer). | Hard, used from ~L15 and high bands. |

### 3.3 Personalities = target-tile functions (original designs)

| Ghost | Chase target |
|-------|--------------|
| **Stalker** | The hunted pac's tile. |
| **Ambusher** | 4 tiles ahead of the pac's direction (clamped to walkable via nearest walkable BFS). |
| **Flanker** | Point reflected from the Stalker through a tile 2 ahead of the pac. |
| **Drifter** | Pac's tile when farther than 8 tiles; its scatter corner when closer. |
| **Warden** (L10+) | Nearest uneaten power orb to the pac if the pac is within 10 tiles of it; else Stalker behaviour. |
| **Tracker** (L15+) | Tile the pac occupied ~1.5 s ago (from a per-pac trail ring buffer in sim state). |

Scatter target: assigned corner per ghost (tier 0 in Phase 1: corner = ghost id mod 4; chase target = nearest alive, unpowered pac). Eyes returning home and ghosts leaving follow precomputed distance fields (`LevelData.dist_to_house`, `dist_to_exit`).

### 3.4 Target-pac selection (multiplayer)

Each ghost picks which pac to hunt with a deterministic utility:
`u(pac) = −dist(ghost, pac) + w_leader·is_leader + w_spread·(−ghosts_already_hunting(pac)) − w_charged·is_charged·∞`
with **hysteresis** (switch only if the new best is better by a margin, minimum 3 s lock) so ghosts don't jitter and pressure is shared across players.

### 3.5 Coordinator (Tier 2)
For each hunted pac, compute its next 2–3 reachable junctions along likely escape routes (junction graph, weighted by pellets ahead). Solve a tiny assignment (≤ 6 ghosts × ≤ 6 junctions, greedy by distance) so ghosts converge from different sides. Re-plan every 0.5 s or on pac junction change.

## 4. Pac bots (offline opponents, online backfill, disconnect takeover)

### 4.1 Decision model: utility evaluation on the junction graph
At each junction (and immediately when danger spikes), for each available direction `d`:

```
score(d) = Σ over lookahead paths p starting with d (depth ≤ D junctions):
              γ^k · ( w_pellet · pellets(p_k) / len(p_k)
                    + w_orb    · orb_value(p_k, ghost_pressure)
                    + w_item   · bonus_item(p_k)
                    + w_hunt   · huntable_rival(p_k)          # when Charged
                    + w_ghost_eat · frightened_ghost(p_k)
                    − w_danger · danger(p_k) )
danger(edge) = Σ ghosts  sigmoid_int( (my_arrival(t) − ghost_arrival(t) + margin) )
```
* `my_arrival` / `ghost_arrival` from BFS distance maps converted to ticks via speeds (integer).
* `danger` includes non-frightened ghosts and Charged rivals.
* Best path per direction is taken (max), then choose the best direction; ties by fixed order.

### 4.2 Behaviour selection (lightweight)
A top-level mode adjusts weights: **Forage** (default) · **Flee** (danger above threshold → w_danger ×4, prefer loops) · **Power play** (orb reachable before ghosts & ghosts near → go for orb) · **Hunt** (Charged → target frightened ghosts / rivals within remaining charge time) · **Respawn caution** (first 2 s after respawn).

### 4.3 Difficulty via `BotProfile` (data)

| Knob | Easy | Normal | Hard | Expert |
|------|------|--------|------|--------|
| Lookahead depth D (junctions) | 1 | 2 | 3 | 4 |
| Reaction delay (ticks before acting on new danger) | 12 | 7 | 4 | 2 |
| Danger perception radius (tiles) | 6 | 9 | 14 | ∞ |
| Mistake rate ε (random non-best choice) | 15 % | 7 % | 2 % | 0 % |
| Uses power-play / hunt | no / no | yes / basic | yes / yes | yes / yes + baits |

Personalities (weight presets): *Glutton* (pellets), *Coward* (danger), *Predator* (hunting rivals), *Balanced*. Offline vs-AI lobbies mix personalities for variety.

### 4.4 Budget
Bot decisions only at junctions (~every 4–8 ticks) → ≤ 0.2 ms per decision on a mid-range phone; 7 bots + 6 ghosts per match fits well within the 1 ms tick budget. A profiler counter per AI module is built in.

## 5. Testing AI
* Unit tests for each target function and state transitions.
* Scenario tests: hand-made micro-mazes asserting a bot flees, takes the orb, avoids a pincer.
* Tournament harness: bots of each profile vs each ghost tier across 1 000 seeds; Elo-style table guides tuning (Expert bot should beat Normal ≥ 80 %).
* Determinism: AI included in golden replay hashes.
