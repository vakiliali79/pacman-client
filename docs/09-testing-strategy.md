# 09 — Testing Strategy

Status: **Revised after architecture review (change D)** — Phase 0 implementation and results in `phase0-report.md`.

## 1. Principles
* The deterministic headless core makes most of the game testable **without rendering or devices**.
* Every bug in rules, generation or AI gets a replay or seed fixture that reproduces it forever.
* CI blocks merges on unit, determinism and golden tests; slower sweeps run nightly.
* Test tooling is dev-only. **Change from the proposal:** instead of GUT we use a ~60-line in-house runner (`tests/run_tests.gd`, `TestCase`) — one dependency fewer, and GUT is not downloadable from this build environment. Go uses the standard `testing` package.

## 2. Test pyramid

| Level | Scope | Tools | When |
|-------|-------|-------|------|
| Unit | `core/`, `levelgen/`, `ai/`, `net/protocol` codec, Go packages (ratings, tickets, results validation) | GUT headless; `go test` | every push |
| Determinism | Golden replays → expected per-checkpoint hashes; snapshot→restore→continue equals uninterrupted run; serialize/deserialize round-trip | GUT + replay fixtures | every push |
| Cross-platform determinism | Same golden replays on Linux x86-64 and ARM64 (CI ARM runner or Android emulator via instrumented headless run) | CI matrix | every push to main, nightly |
| Generator golden | 500 fixed seeds × bands → expected checksums (forces `GEN_VERSION` bump) | GUT | every push |
| Generator sweep | 50 000 seeds/band: validator pass rate, attempts, time | `tests/run_sweep.gd` | nightly |
| Gameplay statistics | Bot play-throughs per band; clear-rate windows; AI tournament | headless sim | nightly |
| Property / fuzz | Random input streams over random seeds: invariants hold (no actor in a wall, pellet count monotonic, scores ≥ 0, no pass-through collisions, tick time bound) | GUT + PCG-driven fuzzer | nightly (short run per push) |
| Protocol fuzz | Malformed/truncated/oversized packets to Arena Server → no crash, peer kicked | headless server + fuzz client | nightly |
| Integration (game) | Headless Arena Server + N headless clients over loopback with link conditioner (latency, jitter, loss) — full match, results match server sim | Godot headless | every push (short), nightly (long) |
| Integration (backend) | docker-compose Postgres + Nakama + Go module: auth, matchmaking→allocation→ticket, result ingestion idempotency, leaderboard authority, migrations up/down | Go tests + compose in CI | every push |
| End-to-end | Compose stack + Arena Server + bot clients: queue → play → results → leaderboard | scripted | nightly |
| Chaos / resilience | Kill/restart client, Arena Server, Nakama, Postgres mid-match; network switch simulation | scripted | weekly + before release |
| Load | `tools/loadtest`: 200 → 1 000 simulated players; measure tick p99, Nakama latency, DB load | Go load tool | per release candidate |
| Performance (device) | FPS, frame time p99, tick time, memory, battery drain over 10 min | Godot profiler + in-game perf overlay; device matrix (low/mid/high Android) | per milestone |
| UX / playtest | Control feel, readability, difficulty curve, fun | moderated sessions + telemetry | each phase exit |
| Security | Tampered replays rejected; client cannot write leaderboards/results/stats; expired/forged tickets rejected; RPC rate limits | Go + Godot tests | every push |

## 2a. Cross-platform determinism tests (Android ARM ↔ Linux x86_64)

**What is compared.** `DeterminismSuite` (`src/diagnostics/determinism_suite.gd`) runs fixed scenarios (classic, 2/4/8-player FFA; scripted "human" inputs, bots, mixed; positive and negative 64-bit seeds; 5 400 ticks = 3 min each). For each scenario it records:

| Requirement | How it is checked |
|---|---|
| Identical initial seeds | `MatchConfig` bytes and level checksum recorded; first-tick state hashed. |
| Identical player inputs | Inputs come from seeded `ScriptedController`s (own `DetRng`) or bots; every input is recorded in a `Replay` and the replay is re-simulated from inputs alone (`test_replay_reproduces_run`). |
| Identical tick sequences | `tick_chain` = SHA-256 over the **full serialized state after every tick** (not only checkpoints), plus `ticks_run`. A divergence at any tick changes the chain. |
| Identical state hashes | Checkpoint hashes every 900 ticks + final hash + final scores. |

**Where it runs.**
1. `tests/determinism/golden_test.gd` compares against `tests/determinism/golden/sim_v<N>.json` on every CI run, on **x86_64** and **ARM64** (native `ubuntu-24.04-arm` runner, plus a qemu-user ARM64 job as fallback).
2. **Android ARM64:** `scenes/determinism_check.tscn` runs the same suite inside the Android app and prints/saves the hashes (`user://determinism_result.json`, logcat line `DETERMINISM_DEVICE`). Phase 1 adds it to the Android CI/device step.
3. Locally: `tools/determinism/run_suite.gd` emits the JSON for diffing.

**Rules that make this hold** (enforced by review + tests): integers only in sim state and logic; signed values kept far below 2⁶³ (GDScript ints are C++ `int64_t`, where overflow is undefined behaviour) — 32-bit multiplies use `IntMath.mul32`; own PRNG (xoshiro128\*\*), reference vectors checked against an independent Python implementation; no `Dictionary`-order dependence on non-insertion order; no engine time/RNG/OS calls; hashes via SHA-256 of a canonical little-endian serialization.

**Known limitations (must be resolved or accepted before relying on replay anti-cheat):**
1. *Android not yet executed.* Phase 0 verified Linux x86_64 (native) vs Linux ARM64 (official Godot ARM64 build under qemu-user — real ARM64 machine code, emulated CPU). The Android build uses a different toolchain (NDK clang, Bionic libc). Because the simulation uses no floating point and no libc math, the residual risk is low but **not zero until a real device run matches the golden file** (Phase 1 exit criterion).
2. *Engine-version coupling.* Golden hashes are valid for the pinned engine (4.7.2). GDScript integer semantics are stable, but `StreamPeerBuffer`/`HashingContext` behaviour is part of the contract; any engine upgrade must re-run the suite on all platforms before release.
3. *Generator not yet covered.* Phase 0 uses a hand-made maze; the level generator (Phase 3) must join the suite with its own golden checksums.
4. *Replay verification scope.* A replay proves that the claimed inputs produce the claimed score. It does **not** prove that a human produced the inputs (bots/macros are undetectable by re-simulation alone). Replay verification is therefore an integrity check for offline leaderboards, combined with plausibility checks (input rate, reaction-time statistics) — not a full anti-cheat.
5. *Version retention.* The verifier can only check replays for SIM_VERSIONs it still ships; old versions must be rejected after a forced update.

## 3. Key invariants (asserted in debug builds and fuzz tests)
1. Actors are always on walkable tiles; offsets within bounds.
2. Pellet bitset only loses bits; total score equals sum of scored events.
3. No pac/ghost pair swaps tiles in one tick without a collision check.
4. Same inputs ⇒ same hash (re-run comparison in fuzz).
5. Generated levels pass all validators; generation terminates.
6. Server never accepts a message type outside the client whitelist.

## 4. Determinism regression workflow
* Any change that alters golden hashes must bump `SIM_VERSION` and regenerate fixtures in the same PR, with a reviewer acknowledging the rules change.
* Online desync detection in debug builds: client compares its predicted own-pac state with server state at acknowledged ticks; mismatch statistics are logged.

## 5. Device matrix (minimum)
* Low: Android 10, 3 GB RAM, Mali-G52 class GPU.
* Mid: Android 13, 6 GB RAM, Adreno 6xx class.
* High: current flagship.
* Plus one tablet and one 20:9 tall phone (safe area / notch).

## 6. CI pipelines
* `pacman-client`: lint (gdformat/gdlint optional, dev-only) → unit + determinism + golden → integration (short) → build Android debug APK → build Arena Server Linux export + Docker image (on main).
* `pacman-backend`: `go vet` + `go test` → build plugin with nakama-pluginbuilder → compose integration tests → migration up/down test → image.
* Nightly: sweeps, statistics, fuzz, long integration, e2e; report artefacts (CSV/HTML) attached to the run.

## 7. Definition of done (per feature)
Unit tests, updated fixtures if rules changed, docs touched, runs on a real Android device, no new perf budget violations.
