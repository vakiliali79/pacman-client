# 09 — Testing Strategy

Status: **DRAFT — awaiting approval**

## 1. Principles
* The deterministic headless core makes most of the game testable **without rendering or devices**.
* Every bug in rules, generation or AI gets a replay or seed fixture that reproduces it forever.
* CI blocks merges on unit, determinism and golden tests; slower sweeps run nightly.
* Test tooling is dev-only: GUT (Godot) is excluded from every export; Go uses the standard `testing` package.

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
