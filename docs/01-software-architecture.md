# 01 — Software Architecture Document (SAD)

Status: **Approved with changes; updated after Phase 0** (measured values: `phase0-report.md`).

## 1. Goals and quality attributes

| Attribute | Target |
|-----------|--------|
| Rule parity | Offline client, online server and replay verifier execute **the same GDScript simulation code**. |
| Determinism | Same `(SIM_VERSION, initial state, input stream)` ⇒ same state hash on every tick, on ARM64 and x86-64. |
| Authority | Online: server is the only source of truth for state, scores and results. |
| Modularity | Simulation, rendering, input, networking, AI and level generation are separate modules with one-way dependencies. |
| Performance | *Targets:* sim tick ≤ 1 ms (8 pacs + 8 ghosts) on a mid-range phone (unmeasured until Phase 1); 60 FPS rendering. *Measured (Phase 0, server, x86_64 2.1 GHz):* 0.19 ms per 8-player match-tick, ~0.7 % of a core per match incl. ENet; 32 matches/process verified. No higher capacity is claimed until measured. |
| Testability | The whole game can be simulated headless (no scene tree, no rendering) at thousands of ticks per second. |

## 2. System context

```
                     ┌──────────────────────────── Linux VPS ────────────────────────────┐
┌──────────────┐ HTTPS/WSS (443)  ┌─────────┐     ┌──────────────┐   SQL   ┌────────────┐ │
│ Android      │─────────────────▶│  Caddy  │────▶│   Nakama     │────────▶│ PostgreSQL │ │
│ client       │  auth, matchmak.,│  (TLS)  │     │ + Go module  │         │ (nakama +  │ │
│ (Godot 4)    │  leaderboards,   └─────────┘     │ "arena"      │         │  arena)    │ │
│              │  notifications                   └──────▲───────┘         └────────────┘ │
│              │                                         │ results / heartbeat (HTTP,     │
│              │  UDP (ENet) gameplay                    │ private network, HMAC)         │
│              │────────────────────────────────▶┌───────┴────────┐                       │
└──────────────┘  7777-77xx                      │ Arena Server ×N │ headless Godot,       │
                                                 │ (many matches   │ same core/ code       │
                                                 │  per process)   │ + replay verifier     │
                                                 └─────────────────┘                       │
                     └─────────────────────────────────────────────────────────────────────┘
```

* **Client** — Godot 4 Android app. Runs the full simulation offline; online it predicts the local avatar and renders server state.
* **Nakama** — identity, sessions, matchmaker, server allocation, leaderboards, profiles/stats via custom Go RPCs, notifications, friends/parties (later).
* **Arena Server** — headless Godot export of the same project with the `dedicated_server` feature tag. Hosts authoritative matches and verifies single-player replays.
* **PostgreSQL** — Nakama's own tables plus our `arena` schema.

## 3. Layered module architecture (client/server Godot project)

Dependencies point **downwards only**. Lower layers never reference higher layers, Nodes, or the scene tree.

```
┌────────────────────────────────────────────────────────────────────────────┐
│ app/      Autoloads: App (state machine), SceneRouter, Settings, SaveData,  │
│           Services (service locator), Log, Platform (Android bridge)        │
├────────────────────────────────────────────────────────────────────────────┤
│ ui/       Menus, HUD, lobby, results, profile, leaderboards                 │
├───────────────────────────────┬────────────────────────────────────────────┤
│ view/     Rendering of sim    │ input/   Touch/swipe/D-pad/keyboard →       │
│ state: maze mesh, actors,     │          InputIntent (direction + tick)     │
│ pellets (MultiMesh), FX,      │                                             │
│ camera, audio cues            │                                             │
├───────────────────────────────┴────────────────────────────────────────────┤
│ session/  GameSession drivers — the ONLY place that wires things together:  │
│           LocalSession (offline), OnlineClientSession (predict+reconcile),  │
│           ServerMatch (authoritative, on Arena Server), ReplaySession       │
├──────────────────────────┬───────────────────────────┬─────────────────────┤
│ net/  protocol codec,    │ online/  Nakama wrapper:   │ server/ Arena Server │
│ transport (ENet/WS),     │ auth, matchmaking, RPCs,   │ host loop, ticket    │
│ prediction, interp.,     │ leaderboards, reconnect    │ verify, match mgr,   │
│ link conditioner         │ bookkeeping                │ result reporter,     │
│                          │                            │ replay verifier      │
├──────────────────────────┴───────────────────────────┴─────────────────────┤
│ ai/       Ghost brains, Pac bot brains, pathing (BFS fields, junction graph)│
│ levelgen/ Maze generator, validators, difficulty curve, fallback library    │
├────────────────────────────────────────────────────────────────────────────┤
│ core/     Deterministic simulation: fixed-point math, PCG32, grid, actors,  │
│           movement, collisions, rules, game modes, events, state hash,      │
│           serialization (snapshot/restore), replay format                   │
└────────────────────────────────────────────────────────────────────────────┘
```

Rules:
* `core/` depends on nothing but GDScript built-ins (`PackedByteArray`, `PackedInt32Array`, `StreamPeerBuffer`, `RefCounted`). No `Node`, no `Input`, no `Time`, no `randi()`, no floats in state.
* `ai/` and `levelgen/` depend only on `core/` and are invoked **from inside the simulation** (ghost AI, bots) or **before it** (levelgen), so they run identically offline, on the server and in the verifier.
* `view/` reads sim state and consumes sim events; it never mutates the sim.
* `input/` produces `InputIntent`s; it never touches actors.
* `net/` knows the sim only through `SimSnapshot` / `SimEvent` / `InputFrame` serialization in `core/`.
* `server/` and `online/` are excluded from the exports that do not need them (export filters per preset).

## 4. The simulation core

### 4.1 Model

```
Simulation (RefCounted)
 ├─ config: MatchConfig          # mode id, ruleset, player slots, seeds, versions
 ├─ level: LevelData             # immutable grid, spawns, tunnels, junction graph
 ├─ state: SimState              # ALL mutable state; cloneable, serializable, hashable
 │   ├─ tick: int
 │   ├─ rng: Pcg32               # single stream; sub-streams derived by hashing
 │   ├─ pellets: PackedByteArray # bitset
 │   ├─ pacs:   Array[PacState]  # sorted by slot
 │   ├─ ghosts: Array[GhostState]# sorted by id
 │   ├─ items:  Array[ItemState]
 │   ├─ mode_state: ModeState    # timers, team scores, phase
 │   └─ scores, lives, flags...
 ├─ controllers: Array[Controller]  # per pac: HumanInputController / BotController / NetworkController
 ├─ mode: GameMode               # rule hooks (see 4.4)
 └─ step(inputs: InputFrame) -> Array[SimEvent]
```

### 4.2 Fixed tick

* `Simulation.HZ = 30`. The driver (`session/`) accumulates real time and calls `step()` 0..N times per rendered frame (bounded catch-up). Rendering interpolates between the previous and current state using the leftover fraction.
* Tick order (fixed, documented in `simulation.gd`, tested):
  1. Apply inputs (by slot) → each pac's *buffered intent* (9 ticks).
  2. Timers: power, shield, respawns (mode hook `on_pac_respawned`), ghost modes, scatter/chase phase (paused while any pac is powered), bonus item.
  3. Move pacs (by slot): immediate reversal, late cornering, advance (decisions at tile centres, leftover budget carries on).
  4. Move ghosts (by id): AI decision at each tile centre; tunnel/fright/house speeds.
  5. Pickups: contested items go to the pac nearest the tile centre, exact ties → sim RNG.
  6. Collisions pac↔ghost then pac↔pac, **sampled along each actor's path** (below).
  7. Level clear (mode hook `on_level_cleared`: Classic loads the next level) or bonus spawn.
  8. End check (`check_end`); increment tick.
* **Collision model (sim v2).** Every actor's movement this tick is recorded as path segments; each path is sampled at 8 evenly spaced times and two actors collide if any pair of samples is closer than `collide_radius` (512 units, Manhattan, wrap-aware). Each sub-step moves ≤ 60 units, far below the radius, so actors can never pass through each other. The fuzzer checks this independently (order along a corridor never flips without a collision).

### 4.3 Fixed-point movement

* Grid tiles are integers; actor position = last tile centre `(tx, ty)` + progress `prog ∈ [0, 1024)` towards the next tile in `dir` (`TILE = 1024` units). Implemented in `core/sim/movement.gd`.
* Speeds are units/tick (e.g. pac base speed `330` ≈ 9.7 tiles/s at 30 Hz). Per-level speed modifiers are integer percentages applied with integer division (rounding defined).
* Turning: an intent persists in a buffer for `turn_buffer_ticks` (default 9 ≈ 300 ms) and executes at the next tile centre where the direction is open; distance left after reaching the centre continues in the new direction, so turning costs no speed. **Late cornering:** an intent arriving up to `corner_window` (200) units after passing a centre still takes that turn, keeping the distance travelled. Reversal is always immediate. Pacs stop against walls; only ghosts leaving or returning home may use the house gate.

### 4.4 Game modes

`GameMode` is a script implementing hooks; numeric tuning lives in a `Ruleset` resource (data), so balance changes do not need code changes.

```
on_setup(sim)                 on_pellet_eaten(sim, pac, kind)
on_pre_tick(sim)              on_pac_caught_by_ghost(sim, pac, ghost)
on_post_tick(sim)             on_pac_caught_by_pac(sim, hunter, victim)
check_end(sim) -> EndResult   compute_placements(sim) -> Array
```

Modes: Classic Endless, Daily Challenge, Arena FFA, Team Arena, Last Pac Standing (see GDD).

### 4.5 Events

The sim returns a list of small immutable `SimEvent`s per tick (`PelletEaten`, `PowerStarted`, `GhostEaten`, `PacDied`, `PacRespawned`, `ItemSpawned`, `LevelCleared`, `MatchEnded`, …). Consumers:
* `view/` → animations, particles, audio, haptics, camera shake.
* `server/` → reliable event channel to clients, stats aggregation.
* tests → assertions.

### 4.6 Snapshot / restore / hash

`SimState.serialize() -> PackedByteArray`, `SimState.deserialize()`, `SimState.clone()`, `SimState.hash_hex()` (SHA-256 over the canonical little-endian serialization, first 64 bits; native and platform-independent). PRNG: xoshiro128** (`DetRng`), chosen because every operation stays inside GDScript's int64 without overflow. Used for: reconnection, client rollback prediction, replay checkpoints, desync detection, tests.

### 4.7 Replays

**Replay format v1** (`core/io/replay.gd`): `"PARP" | format | zstd(body) | SHA-256 trailer`; body = SIM/GEN versions, `MatchConfig` bytes, `Ruleset` bytes, level reference + checksum, inputs as per-slot run-length runs, checkpoints every 300 ticks (tick, 64-bit hash), final tick/hash/end reason/scores. The trailer only catches corruption; `ReplayVerifier` re-simulates and rejects any mismatch (inputs, checkpoints, final hash, scores, non-default ruleset, unknown level, structural tampering). 3-minute 8-player replays: 0.4–29 KB (bots press a key nearly every tick). Same format offline and online.

## 5. Session drivers (how the same core is used)

| Driver | Where | Inputs from | Authority | Notes |
|--------|-------|-------------|-----------|-------|
| `GameSession` (`src/game/`) | client | `input/` + bot controllers | local | Offline Classic and Arena vs AI. Fixed 30 Hz step from a variable frame rate (catch-up capped at 4 ticks/frame), ready / pause / level-clear / game-over flow, restart, replay recording and saving. No Node or rendering access, so it is tested headless. |
| `ServerMatch` | Arena Server | network input frames + bots | **authoritative** | Many per process. Produces snapshots, events, results. |
| `OnlineClientSession` | client | local input + server snapshots | none (predicts) | Predicts own pac, interpolates others, reconciles. |
| `ReplaySession` | client / server verifier | replay file | — | Playback or max-speed verification. |

## 6. Rendering architecture

Implemented in Phase 2 (`src/view/`), all drawn in code (no image assets):

* **Maze:** `MazeLayer` draws neon outlines of the wall regions (collinear segments merged, rounded inner and outer corners, gate bar) **once per level** into a `SubViewport` (`UPDATE_ONCE`); the game shows that texture, so the maze costs one draw call per frame. *(Planned: `ArrayMesh` + glow shader; the render-to-texture approach gives the same per-frame cost with antialiased lines and no shader.)*
* **Pellets:** one `MultiMeshInstance2D`; an eaten pellet's instance colour is set to transparent (no re-allocation); rebuilt only on a new level.
* **Power orbs and bonus:** a small layer redrawn each frame (pulse animation).
* **Actors:** one `ActorsLayer` canvas item draws all drones and mines, interpolated between ticks by `Interp`: late corners go through the tile centre, reversals are straight, tunnel exits slide out of one edge and in at the other (the view clips to the maze), respawns snap.
* **Effects:** `FxLayer`, a CPU particle/ring/pop-up list (max 256 particles), drawn only while something is alive.
* **Layout:** whole-pixel tile size fitted to the display safe area; portrait = HUD on top, D-pad below; landscape = HUD left, D-pad right.
* **Renderer:** **Compatibility (OpenGL ES 3)** for both desktop and mobile. *(Changed in Phase 2 from Mobile/Vulkan: the game is purely 2D, Compatibility has lower per-frame overhead on phones, runs on GLES3-only devices, and is what the Xvfb screenshot/smoke pipeline renders with.)*
* **Frame pacing:** `max_fps = 60`, V-Sync on; menus use low-processor mode (redraw only on change); the screen-keep-on flag is set only during play.

## 7. Input architecture

`SwipeInput` (whole screen, `_unhandled_input`) emits a direction as soon as the finger has moved a threshold in **density-independent pixels** (7/11/16 dp for high/medium/low sensitivity), re-anchoring so several turns fit in one touch; keyboard arrows/WASD on desktop. `DPad` (optional, GUI control) follows the finger's angle from its centre and reports a **held** direction. Both feed `GameSession`: `push_dir()` (one-shot) and `set_held()` (re-sent every tick while held). The intent is applied on the **next simulation tick** (on average half a tick, ≤ 33 ms); a chevron ahead of the player shows the requested turn in the same frame as the touch. The overlay reports the measured input-to-tick latency. Haptics through `Input.vibrate_handheld` (setting-controlled, on death only).

## 8. Networking architecture (summary)

Full detail in `05-multiplayer-architecture.md`.
* Meta-game (auth, matchmaking, leaderboards, profiles) → Nakama over HTTPS/WSS.
* Gameplay → ENet (low-level `ENetConnection`, DTLS in production) to the Arena Server; binary protocol `NetMsg` (channel 0 reliable ordered: control & events; channel 1 unreliable: inputs & snapshots). Chosen after the Phase 0 comparison (doc 05 §4).
* Admission by **signed match ticket** issued by Nakama (HMAC-SHA256, verified locally by the Arena Server).
* Results reported server→Nakama over the private network; clients never submit results.

## 9. Backend architecture (summary)

Nakama Go runtime module `arena` (in `pacman-backend`):
* `auth`: device auth + Google account linking hooks, display name validation.
* `matchmaking`: queue definitions, `MatchmakerMatched` hook → allocation.
* `fleet`: Arena Server registry (heartbeat RPC), capacity-aware allocation.
* `tickets`: HMAC ticket issuing, active-match lookup for reconnection.
* `results`: idempotent match result ingestion → match history, stats, ratings, leaderboards in one transaction.
* `replays`: single-player replay intake → verification queue → verified score → leaderboard.
* `profiles`, `stats`, `seasons`, `daily`: read RPCs and scheduled jobs.

## 10. Cross-cutting concerns

* **Configuration:** `Ruleset` and `DifficultyCurve` as `.tres` resources in the Godot project; server-side Nakama config via YAML + env. Remote config (feature flags, min client version) served by a Nakama RPC.
* **Versioning:** `SIM_VERSION`, `GEN_VERSION`, `PROTOCOL_VERSION` constants; handshake rejects mismatches with an "update required" message.
* **Logging:** structured logs (JSON on server). Client log ring buffer attached to bug reports.
* **Telemetry:** Nakama Prometheus metrics; Arena Server exposes counters via heartbeat payload (tick time p50/p99, matches, players).
* **Security:** see `05-multiplayer-architecture.md` §10 and backend DB doc.
* **Localisation:** Godot `TranslationServer`, CSV source, English first.
* **Accessibility:** colour-blind palettes, reduced motion, haptics toggle, adjustable swipe sensitivity, left-handed layout.

## 11. Key interfaces (sketch, not final code)

```gdscript
# core/sim/simulation.gd
class_name Simulation extends RefCounted
func _init(config: MatchConfig, level: LevelData) -> void
func step(frame: InputFrame) -> Array[SimEvent]
func get_state() -> SimState          # read-only for views
func snapshot() -> PackedByteArray
func restore(bytes: PackedByteArray) -> void
func state_hash() -> int

# core/controllers/controller.gd
class_name Controller extends RefCounted
func decide(sim: Simulation, slot: int) -> int   # returns Dir or Dir.NONE

# levelgen/level_generator.gd
class_name LevelGenerator extends RefCounted
static func generate(spec: LevelSpec) -> GenerationResult  # {level, attempts, report}

# net/transport.gd
class_name Transport extends RefCounted
signal packet_received(peer_id: int, channel: int, bytes: PackedByteArray)
func send(peer_id: int, channel: int, bytes: PackedByteArray, reliable: bool) -> void
```
