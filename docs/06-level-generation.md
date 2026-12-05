# 06 — Procedural Level Generation

Status: **Revised after architecture review (change C)** — dead ends and tactical traps are allowed within measured limits.

## 1. Goals

1. **Unlimited:** level `n` of a run is a pure function `generate(spec(run_seed, n))`.
2. **Deterministic:** same `(GEN_VERSION, LevelSpec)` ⇒ byte-identical `LevelData` on every platform.
3. **Always valid:** every level returned has passed the validator suite; generation always terminates.
4. **Recognisable genre feel:** one-tile-wide corridors, few open areas, mostly looping corridors, central ghost house, wrap tunnels — with **intentional dead ends, pockets and choke points** as tactical features.
5. **Fair in multiplayer:** symmetric or measured-balanced spawn advantage.
6. **Fast:** ≤ 30 ms on a mid-range phone (one level, including validation and retries on average).

## 2. Inputs and outputs

```
LevelSpec {
  seed: int (64-bit), gen_version: int,
  width, height: int            # tiles, odd widths preferred; scaled by players & level band
  symmetry: MIRROR_X | ROT_2 | ROT_4 | NONE_BALANCED
  player_count: 1..8, ghost_count: int
  min_loops_per_junction_pct: int, max_corridor_len: int, block_size_min/max: int
  max_pocket_depth: int, max_pocket_ratio_pct: int, max_chokepoints: int, max_open_areas: int
  tunnel_pairs: 0..3, power_orbs: int, pellet_exclusion: [rects]
  variant: NONE | DARK | RUSH | FRAGILE
}
LevelData {
  width, height, tiles: PackedByteArray   # WALL, PATH, TUNNEL, GHOST_HOUSE, GATE
  pellets: PackedByteArray (bitset), power_orbs: PackedInt32Array
  pac_spawns: PackedInt32Array, ghost_house: Rect2i, ghost_exit: int, bonus_spawn: int
  tunnels: Array[{a:int, b:int}], junction_graph: JunctionGraph, checksum: int (FNV-1a 64)
}
```

Seeds: `level_seed = hash64(run_seed, level_index)`; attempt seeds `hash64(level_seed, attempt)`; sub-streams per stage `hash64(attempt_seed, stage_id)` so changing one stage does not reshuffle the others. RNG: own PCG32 (`core/math/pcg32.gd`), integer only.

## 3. Pipeline

```
spec ─▶ 1 Lattice ─▶ 2 Reserve ─▶ 3 Block packing (fundamental region)
     ─▶ 4 Symmetry expand ─▶ 5 Tunnels ─▶ 6 Repair ─▶ 7 Validate ──fail──▶ retry (≤ 32)
                                                          │pass                 │exhausted
                                                          ▼                     ▼
                                              8 Placement & graph      curated fallback maze
                                                          ▼            (original, pre-validated)
                                                      LevelData
```

### Stage 1 — Lattice
Work on a **cell lattice**: cell `(i, j)` maps to tile `(2i+1, 2j+1)`; the tiles between cells are potential wall or corridor. This guarantees corridors are exactly one tile wide and walls are at least one tile thick. Only the *fundamental region* is generated (half for `MIRROR_X`, quarter for `ROT_4`, …).

### Stage 2 — Reserve
Mark reserved cells: ghost house (centre, 3×2 cells with a gate), the corridor ring around it, pac spawn cells (placed in symmetric positions, far from the house), tunnel rows on the outer edge.

### Stage 3 — Block packing (core of the maze look)
Walls are grown as **polyomino blocks** inside the fundamental region; corridors are the one-tile gaps between blocks.
```
cells = unreserved cells of fundamental region
while cells has a free cell (scan order randomised by rng, but deterministic):
    start = next free cell
    target = rng.range(block_size_min, block_size_max)      # e.g. 1..5 cells
    block = {start}
    while |block| < target:
        candidates = free neighbours of block (sorted by cell index for determinism)
        filter out candidates that would touch another block without a 1-tile gap
        if empty: break
        block += candidates[rng.next(|candidates|)] weighted toward straight/L/T shapes
    fill block as WALL (interior tiles between its cells too)
```
Corridor tiles = all non-wall tiles. Tunables (block size, shape weights) are what make easy levels open and hard levels twisty.

### Stage 4 — Symmetry expand
Mirror / rotate the fundamental region into the full grid. `NONE_BALANCED` (for 3, 5, 6, 7 players) generates the full grid and relies on the fairness validator.

### Stage 5 — Tunnels
Open `tunnel_pairs` wrap corridors on opposite edges at rows/columns where both sides have corridor dead-ends adjacent to the border; mark tiles `TUNNEL` (ghost slowdown).

### Stage 6 — Repair
Deterministic local fixes, repeated until stable (bounded). Repairs no longer remove *every* dead end; they only enforce the budgets below.
* **Pockets too deep** (a dead-end branch longer than `max_pocket_depth`): open the wall that shortens it most, or fill its tip back.
* **Too many pocket tiles** (above `max_pocket_ratio`): open connectors in the deepest pockets first until within budget.
* **Open 2×2 areas** beyond `max_open_areas`: place a 1-tile wall where it keeps connectivity.
* **Over-long corridors:** cut a connector through the adjacent wall block at the midpoint.
Repairs are applied symmetrically when symmetry ≠ NONE.

### Stage 7 — Validation

Definitions used below (all integer graph algorithms over ≤ ~2 000 tiles, O(N+E)):
* **Core** = the largest 2-edge-connected component of the walkable tile graph (tiles that lie on at least one cycle; computed with Tarjan's bridge algorithm). Movement inside the core always has an alternative route.
* **Pocket tile** = walkable tile outside the core (dead-end branches and the corridors hanging off them). **Pocket depth** = BFS distance from the tile to the core.
* **Choke point** = a bridge edge whose removal splits off a component containing ≥ `choke_min_size` tiles (two areas linked by a single corridor).

| ID | Rule (✱ = hard requirement from the review) | Default (tunable per band) |
|----|------|------|
| V1 ✱ | **Essential objectives reachable:** one walkable component (tunnels included); every pellet, power orb, bonus spawn, ghost-house exit and pac spawn reachable from every pac spawn. | — |
| V2 ✱ | **No permanent traps:** (a) no walkable region without an exit (implied by V1); (b) every pocket has depth ≤ `max_pocket_depth`, so a cornered player is caught by *play*, never sealed in by *geometry*; (c) every dynamic map element (gates, *Fragile* variant seals, future doors) is validated in **every reachable open/closed configuration**: V1 must hold in all of them, i.e. no state can disconnect a player from the core. | depth ≤ 4 (L1) … ≤ 6 (cap) |
| V3 ✱ | **Spawn safety & fairness:** no pac spawn in a pocket; spawn ≥ `min_spawn_house_dist` from the ghost house; for multiplayer, per spawn: distance-weighted pellet value, distance to nearest power orb, distance to house, and *number of pocket tiles within radius R*; max/min ratio ≤ 1.10 (symmetric layouts pass exactly). | ratio ≤ 1.10 |
| V4 ✱ | **Minimum playability:** core contains ≥ `min_core_ratio` of walkable tiles; cyclomatic number of the junction graph ≥ `min_loops`; longest corridor ≤ `max_corridor_len`; junctions ≥ `min_junctions`; open 2×2 areas ≤ `max_open_areas`. | core ≥ 80 % (L1) … ≥ 70 %; loops ≥ 0.30 × junctions |
| V5 | **Trap budget:** pocket tiles ≤ `max_pocket_ratio` of walkable tiles; choke points ≤ `max_chokepoints`. Dead ends are *features*, so the budget is a range, not zero. | pockets 0–12 %; chokes ≤ 2 |
| V6 ✱ | **Essential items collectable through valid play:** every power orb has ≥ 2 distinct approach routes from the core *or* sits in a pocket of depth ≤ 2 (a deliberate "bait" orb, max 1 per maze); bonus-item spawn is in the core; no pellet is reachable only through a tile that is solid in some dynamic configuration for the whole level. | bait orbs ≤ 1 |
| V7 | Ghost house exit reachable by ghosts; ghosts can reach every core tile. | — |
| V8 | Power orb spread: pairwise BFS distance ≥ D; ≥ 1 per quadrant (when ≥ 4 orbs). | — |
| V9 | Pellet count within `[min, max]` for the size band. | — |

"**Solvable**" therefore means: every objective is reachable (V1), the player can never be sealed in by geometry or by any dynamic map state (V2), essential items can be collected and escaped from (V6), and the map has enough route choice to be playable (V4). Whether the *ghost pressure* makes a level fair is checked statistically (§6), not per level, because it depends on AI and speeds.

Tactical traps that are explicitly allowed: short dead-end pockets (incl. ones holding pellets), one "bait" power orb in a shallow pocket, single-corridor choke points between areas, and tunnels. Traps that are rejected: pockets deeper than the band limit, pockets at spawns, any configuration that disconnects the map, and items that can only be reached by a route that a dynamic element can close.

### Stage 8 — Placement and graph
* Pellets on every `PATH`/`TUNNEL` tile except ghost house, gate, spawn tiles and exclusion rects.
* Power orbs: one near each quadrant's outermost junction, symmetric; count from spec.
* Bonus spawn: junction closest to centre below the house.
* Build the **junction graph** (nodes = tiles with degree ≥ 3 or tunnel ends; edges = corridors with length and pellet list). Used by AI, validators and the minimap.
* Compute checksum.

### Retries and termination
Up to 32 attempts with new attempt seeds. If all fail (expected rate < 0.01 %, monitored in CI), return a **curated fallback maze** for the size band (hand-made, original, pre-validated), selected by `level_seed % n_fallbacks`. Generation therefore always terminates and is still deterministic.

## 4. Difficulty curve (`difficulty_curve.gd`)

Deterministic function of `level_index` (Classic) or queue band (multiplayer). Example defaults (all tunable in `assets/data/difficulty/*.tres`):

| Parameter | L1 | L5 | L10 | L20 | Cap (L30+) |
|-----------|----|----|-----|-----|------------|
| Grid (tiles) | 21×23 | 25×27 | 27×31 | 29×33 | 31×35 |
| Ghosts | 3 | 4 | 4 | 5 | 6 |
| Ghost speed (% of pac) | 75 | 82 | 90 | 96 | 100 |
| Frightened (s) | 7 | 5 | 3 | 1.5 | 1 |
| AI tier (see AI doc) | 0 | 1 | 1 | 2 | 2 |
| Block size range | 2–5 | 1–5 | 1–4 | 1–3 | 1–3 |
| Min core ratio (%) | 80 | 78 | 75 | 72 | 70 |
| Max pocket depth | 4 | 4 | 5 | 6 | 6 |
| Pocket tiles (%) | 0–6 | 0–8 | 0–10 | 0–12 | 0–12 |
| Max corridor length | 10 | 12 | 13 | 14 | 14 |
| Power orbs | 4 | 4 | 4 | 4 | 4 |

* After the cap, variety continues (new seeds, variants, themes) and score multipliers grow; difficulty plateaus so runs stay winnable.
* Variant levels every 5th level.
* **DDA** (Classic only, disabled for any leaderboard-eligible run): band offset ∈ {−1, 0, +1} from rolling deaths/clear time; applied to ghost speed and frightened time only, never to maze structure (so seeds stay comparable).

Multiplayer grid scaling: `area ≈ classic_area × (0.6 + 0.15 × players)`, rounded to the symmetry's constraints.

## 5. Determinism rules for generator code

* Integer math only; no `float`, no `sqrt` (use squared or BFS distances).
* Iterate cells in index order; when randomness is needed, shuffle with PCG32 (Fisher–Yates), never rely on hash ordering.
* No engine RNG, no `Time`, no `OS` calls.
* `GEN_VERSION` bump whenever output for any seed changes; enforced by golden checksum tests (500 fixed seeds × size bands).

## 6. Offline quality assurance (CI / nightly)

* **Seed sweep:** 50 000 seeds per band → validator pass rate, attempts histogram, generation time p50/p99 (headless Godot on CI).
* **Trap-quality metrics:** pocket ratio, deepest pocket, choke points, bait orbs per band — tracked so tactical features stay within design intent.
* **Play-through simulation:** for 2 000 seeds per band, run the reference Pac bot (expert profile) against the band's ghost configuration headless at max speed; record clear rate, deaths, time. Acceptance per band: clear rate within target window (e.g. L1 ≥ 95 %, L20 40–70 %). Outlier seeds are saved as regression fixtures.
* **Metric dashboard** (CSV → simple HTML report): loopiness, corridor length distribution, dead-end repairs per level, fairness ratios.
* **Visual inspector** (`tools/maze_viewer`) to page through seeds.

## 7. Online use

The Arena Server generates the maze and sends `LevelData` (≈ 1 KB, compressed) in WELCOME; clients do not regenerate it (AD-3). Daily Challenge and verified Classic runs use client-side generation, and the verifier regenerates with the replay's `GEN_VERSION` and compares checksums.
