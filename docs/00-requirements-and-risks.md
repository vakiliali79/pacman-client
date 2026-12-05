# 00 — Requirements Analysis & Technical Risks

Status: **Approved with changes (A–E); Phase 0 complete — see `phase0-report.md`**  ·  Project codename: **Pacman Arena**

This document comes first on purpose: the architecture in the other documents is shaped by the risks identified here.

---

## 1. Requirements restated (and made testable)

| # | Requirement | Interpretation / acceptance criterion |
|---|-------------|----------------------------------------|
| R1 | Single-player offline | Full game playable with no network, no account. |
| R2 | Offline vs 1–7 AI | Same arena rules as online FFA; bots are AI "pacs", ghosts stay as hazards. |
| R3 | Online 2–8 players | Matchmade and private (code) matches; bots may backfill casual queues. |
| R4 | Procedural, unlimited levels | Level `n` is derived from `(run_seed, n)`; no level is stored; every generated level passes validation. |
| R5 | Progressive + dynamic difficulty | Deterministic difficulty curve per level index; optional dynamic adjustment only where scores are not competitive. |
| R6 | Android touch controls | Swipe + optional D-pad, input buffering, ≤ 1 frame input-to-intent latency, left/right-hand layouts. |
| R7 | Multiple game modes | Modes are data + small rule hooks on one shared simulation. |
| R8 | Profiles, stats, scores, leaderboards | Stored server-side; leaderboards writable **only** by the server. |
| R9 | Reconnection | A dropped player can rejoin a running match within a grace window and resume with full state. |
| R10 | Server-authoritative competitive play | Server runs the simulation; clients send only inputs. |
| — | Offline and online share rules | One simulation codebase, used by the offline client, the online server and the replay verifier. |
| — | Deterministic where practical | Same seed + same inputs ⇒ bit-identical state hash. |
| — | Never trust client scores | Online: server computes results. Offline scores reach leaderboards only via server re-simulation of a replay. |

---

## 2. Technical risks (ranked)

Severity = impact × likelihood (H/M/L). Each risk has a mitigation and the phase in which it is retired (see `08-roadmap.md`).

### RISK-1 (H) — Nakama cannot run GDScript → rules would be written twice
Nakama's authoritative matches run in Go, TypeScript or Lua. If the online simulation lives in Nakama, the offline simulation (GDScript) and the online one (Go) **will** drift: different collision edge cases, different AI, different scores. That breaks the "same core rules" requirement and makes replay verification impossible.

**Mitigation (proposed architecture decision AD-1):** run the authoritative simulation in a **headless Godot "Arena Server"** built from the *same* project and the *same* `core/` GDScript as the client. Nakama does what it is good at — accounts, matchmaking, leaderboards, storage, notifications, social — and allocates matches onto Arena Server processes. Retired in Phase 0 (spike) and Phase 6.

*Rejected alternative:* Nakama Go authoritative match + GDScript port with cross-implementation golden tests. Cheaper to operate, but doubles every rules change forever and still cannot verify offline replays.

### RISK-2 (H) — Floating-point non-determinism in GDScript
GDScript `float` is 64-bit; results can differ across CPU architectures/compilers for transcendental functions, and `Vector2` is 32-bit float. Android (ARM64) client vs x86-64 server must agree for replay verification and client prediction.

**Mitigation:** the simulation uses **integers only** — fixed tile grid, sub-tile positions in integer units (`TILE = 1024` units), speeds in units/tick, own PCG32 RNG, no `randf()`, no physics engine, no `Vector2` in sim state, ordered iteration only. Every tick can produce a 64-bit state hash. A CI test runs the same replays on x86-64 and an ARM64 runner/emulator and compares hashes. Retired in Phase 1.

*Phase 1 status:* hashes match `sim_v2.json` on x86_64 and on ARM64/32-bit ARM under qemu-user (exported pack); a real Android phone run is still pending, so the risk stays open until it matches.

### RISK-3 (H) — Latency on mobile networks for a precise grid game
Pac-style movement is all about turning exactly at junctions. 80–200 ms mobile RTT with jitter makes naïve server authority feel unresponsive.

**Mitigation:** client-side prediction of the local avatar using the shared core, **turn buffering** (a swipe is remembered and executed at the next valid junction), a **cornering window** (turn accepted slightly before/after the tile centre), entity interpolation for remote actors, server reconciliation. Optional upgrade: full-state rollback prediction (possible only because the core is deterministic and cloneable). Network conditions simulator built into the client for testing. Retired in Phase 6–7.

### RISK-4 (M) — Headless Godot server cost and density
One OS process per match wastes RAM (~60–120 MB each).

**Mitigation:** one Arena Server process hosts **many matches** (sim objects are plain `RefCounted`, no scene tree per match). **Phase 0 measured:** ~0.7 % of a core and ~49 KB per 8-player match; 101 MB RSS per process; 32 matches (256 players) per process verified healthy. Capacity above 32 matches/process is unproven until tested with a separate load generator (Phase 6).

### RISK-5 (M) — Procedural mazes that are unfair, boring or unwinnable
Random mazes easily produce dead ends, ghost traps, long corridors, unfair multiplayer spawns.

**Mitigation:** constructive generator with strong structural constraints + a validator suite (reachability of all objectives, no permanent traps incl. every dynamic map state, bounded dead-end pockets and choke points, minimum loop/core ratio, spawn fairness, power-orb spread) + bounded retries + curated fallback mazes. Offline (CI) statistical validation by bot play-throughs across thousands of seeds per difficulty band. See `06-level-generation.md`. Retired in Phase 3.

### RISK-6 (M) — Generator/simulation version drift
A client on an older build generates a different maze from the same seed.

**Mitigation:** `GEN_VERSION` and `SIM_VERSION` constants; golden "seed → checksum" tests force a version bump on any change. **Online matches transmit the full maze** (≈1 KB compressed) rather than only the seed, so drift can never desync a live match. Replays store versions; the verifier rejects unsupported versions; minimum-client-version gate in Nakama.

### RISK-7 (M) — Android lifecycle and reconnection
Android pauses/kills apps when backgrounded; networks switch Wi-Fi ↔ cellular; ENet connections die silently.

**Mitigation:** server keeps the slot for a grace window (default 45 s); client persists "active match" locally and asks Nakama for a fresh ticket on resume; server sends a full state snapshot on rejoin; deterministic policy for the absent avatar per mode. See `05-multiplayer-architecture.md` §8.

### RISK-8 (M) — Intellectual property
"Pac-Man", "PAC-MAN", the yellow chomping character, ghost names/designs, the original maze, sounds and fruit set are protected (trademark / copyright / trade dress, owned by Bandai Namco). Game *mechanics* are not protected, but **"Pacman Arena" as a store title is very likely to cause a takedown.**

**Mitigation:** use "Pacman Arena" as the internal codename only; pick an original public title, original character and enemy designs, original audio, and never reproduce original maze layouts. Decision needed before Phase 9 (art) and mandatory before store submission.

### RISK-9 (M) — Cheating
Modified APKs, memory editing, fake score submission, packet injection.

**Mitigation:** online results only from the server; clients send direction intents only (validated, rate-limited); offline leaderboard entries only via **server re-simulation of a replay**; Nakama leaderboards created `authoritative=true` (no client writes); server-to-server calls authenticated with HMAC; anomaly flags table.

### RISK-10 (M) — Android performance & fragmentation
Low-end GPUs, thermal throttling, battery.

**Mitigation:** 2D only; Mobile renderer with Compatibility fallback; MultiMesh for pellets; batched maze mesh; shader-based glow with a "low" quality path that needs no post-processing; no per-frame allocations in the sim; statically typed GDScript; 60 FPS target with 30 FPS battery mode; performance budgets enforced in Phase 9.

### RISK-11 (L) — UDP blocked on some networks
Some corporate/hotel networks block UDP.

**Mitigation:** transport behind an interface; ENet (UDP) by default, `WebSocketMultiplayerPeer` (TCP/TLS) fallback later. Not on the critical path for launch.

### RISK-12 (L) — Single VPS is a single point of failure
**Mitigation:** accept for launch; nightly off-site backups, restore drill, infrastructure as code (Docker Compose), stateless Arena Servers that can move to other hosts. Scale-out path documented in `10-deployment` (backend repo).

### RISK-13 (M) — Scope
Ten deliverables, three runtimes, eight game modes.

**Mitigation:** independent phases with exit criteria; online work starts only after offline core is fun; game modes beyond FFA and Classic are post-MVP.

---

## 3. Architecture decisions requiring approval

| ID | Decision | Recommendation |
|----|----------|----------------|
| AD-1 | Where the authoritative simulation runs | Headless Godot Arena Server sharing `core/` with the client; Nakama for meta-services. |
| AD-2 | Simulation numeric model | Integer fixed-point grid, 30 Hz fixed tick. |
| AD-3 | Online maze transfer | Server sends full maze data, not just the seed. |
| AD-4 | Gameplay transport | **Revised after the Phase 0 comparison:** ENet via low-level `ENetConnection`, DTLS in production; binary protocol (`NetMsg`), no RPC/Synchronizer nodes. Nakama socket for meta traffic only. *Awaiting confirmation.* |
| AD-5 | Persistent store | Nakama's PostgreSQL database; our own tables in a separate `arena` schema with our own migrations. |
| AD-6 | Rating system | OpenSkill (Plackett-Luce), suitable for 2–8 player free-for-all and teams. |
| AD-7 | Dependencies | Client: official Nakama Godot SDK only (from Phase 5). Tests: in-house runner (no GUT). Backend: Nakama, PostgreSQL, Caddy. Nothing else. |
| AD-8 | Public name | Codename now; original title before release (RISK-8). |
| AD-9 | Repo layout | `pacman-client` holds the Godot project **including** the Arena Server entry point (shared core); `pacman-backend` holds the Nakama Go module, SQL migrations and deployment. |
