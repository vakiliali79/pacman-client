# Phase 0 Report — Foundations & Risk Spikes

Date: 2026-12-03 · Branch `ccr-164bdcad-2r3scs` (both repos) · Engine **Godot 4.7.2-stable** · **Nakama 3.42.0** (built from source) · PostgreSQL 16 · Go toolchain 1.27.3 (pinned in `go.mod` to match Nakama)

All numbers below were measured in the build container: 4 vCPU Intel Xeon @ 2.10 GHz, 16 GB RAM, Linux x86_64. Nothing was installed on the production VPS. Raw data is in `results/phase0/`.

## 1. Completed tasks

| # | Task | Result |
|---|------|--------|
| 1 | Project skeleton, both repos | `pacman-client`: Godot project, `src/{core,ai,levelgen,net,server,session,input,diagnostics}`, tests, tools. `pacman-backend`: Nakama Go module (`nakama/`), migrations, config, systemd unit, local stack script. |
| 2 | CI + automated testing | GitHub Actions: client (tests on x86_64 + native ARM64 runner, qemu-ARM64 golden job, network smoke test); backend (`go vet`, `go test -race`, plugin build, migration up/down/up on Postgres 16). Local runs: **29/29 Godot tests pass on x86_64 and ARM64**, all Go tests pass, migrations up→down→up pass. CI has not run on GitHub yet (see §7). |
| 3 | Shared core interfaces | `Simulation` (step / snapshot / restore / hash), `SimState`, `MatchConfig`, `Ruleset`, `GameMode` hooks, `Controller`, `InputFrame`, `SimEvent`, `Replay`, `LevelData`, `NetTransport`, `NetMsg`, `MatchTicket`. |
| 4 | Minimal offline prototype | `scenes/offline_prototype.tscn`: fixed 30 Hz sim, interpolated drawing, swipe + keyboard input, 3 bots, 4 ghosts, power orbs, pac-vs-pac. Placeholder graphics (screenshot: `docs/images/offline_prototype.png`). |
| 5 | Minimal headless server | `src/server/`: one process hosts many matches; lazy match creation from signed tickets; input intake; per-client snapshots; reliable events; bot back-fill; bot takeover on disconnect; reconnect; empty/abandoned/finished match cleanup; drain mode; Nakama heartbeat. |
| 6 | Deterministic simulation test | Golden-hash suite identical on x86_64 and ARM64 (§3). |
| 7 | Networking comparison | Nakama socket vs ENet vs custom UDP, 4 network profiles, plus ENet+DTLS (§4). |
| 8 | Server resource measurement | In-process and networked load tests (§5). |
| 9 | 8-client networking load test | `tools/loadtest/client_swarm.gd` (8 clients per match, silent drop + reconnect). Used in every comparison run and in load steps up to 64 matches / 512 clients. |
| 10 | Findings documented | This report; docs 00, 01, 05, 06, 08, 09, 10 revised. |
| A | Server orchestration | Designed (doc 05 §2) **and prototyped end to end** with Nakama + Go plugin + 2 Arena Servers (§6). |

## 2. Bugs found by the Phase 0 tests (all fixed)

1. **RNG seeding weakness:** the first output depended only on the seed's high 32 bits. Found by comparing against an independent Python reference; the seeding now mixes all four state words.
2. **Bot never turned:** it only decided when exactly on a tile centre at the end of a tick. It now plans from the next centre and buffers the turn, like a human swipe.
3. **Test-proxy artefact:** asyncio timers with equal deadlines are unordered, so the proxy reordered TCP chunks and showed fake "loss" over Nakama. Fixed with an ordered per-direction queue.
4. **Load-test artefact:** swarm processes generated colliding match IDs, so later clients legitimately replaced earlier ones; the first load run was invalid and discarded. Fixed.

## 3. Determinism results (change D)

`DeterminismSuite`: 5 scenarios (classic; FFA with 2, 4 and 8 players; scripted, bot and mixed inputs; positive and negative 64-bit seeds), 22 492 simulated ticks. Recorded: a SHA-256 chain over the full state after **every** tick, checkpoints every 900 ticks, the final hash and final scores.

| Platform | Result | Suite time |
|---|---|---|
| Linux x86_64 (native, official Godot build) | Golden reference | 4.1 s |
| Linux ARM64 (official Godot ARM64 build, qemu-user) | **Identical: all 5 tick chains, checkpoints, finals and scores** | 43 s (emulated) |
| Replay re-simulation from recorded inputs only | Identical final hashes for all 5 scenarios | — |
| Android ARM64 | **Not yet run** (needs Android export templates + device) | — |

Replay size for an 8-player, 3-minute match: 2 856 input changes → **8.6 KB** compressed.

Limitations before relying on replay-based anti-cheat (full list in doc 09 §2a):
* Android has not been executed yet.
* Golden hashes are tied to the pinned engine version.
* The level generator (Phase 3) is not yet covered.
* Replays prove consistency, not that a human produced the inputs.
* Old SIM_VERSIONs must be rejected after updates.

## 4. Transport comparison (change B)

Full table and method: doc 05 §4. Summary at the "mobile" profile (50 ms one way, ±15 ms jitter, 1% loss), 8 clients, 60 s:

| | ENet | Custom UDP | Nakama socket | ENet + DTLS |
|---|---|---|---|---|
| input→ack p50 / p99 | 124 / 166 ms | 124 / 166 ms | 124 / **331** ms | 124 / 172 ms |
| snapshot gap p99 | 62 ms | 62 ms | **214** ms | 62 ms |
| down / up per client | 3.2 / 0.5 KB/s | 2.9 / 0.36 KB/s | **11.4 / 4.5 KB/s** | 3.1 / 0.5 KB/s |
| rejoin after drop | 736 ms | 230 ms | 359 ms | 1 224 ms |
| silent drop detected | 6.6 s | 5.0 s | **24.6 s** | — |
| extra relay CPU | — | — | Nakama +5.6 % core/match | — |

On the "poor" profile Nakama's p99 reaches 552 ms with snapshot gaps up to 843 ms (TCP head-of-line blocking). ENet and UDP stay at 255–283 ms p99 with gaps of at most 152 ms.

**Recommendation: Godot ENet** (low-level `ENetConnection`) with **DTLS** in production, and Nakama's socket for meta traffic only. This needs your confirmation (§8).

## 5. Performance & scalability (change E)

**In-process simulation cost** (`tools/bench/sim_bench.gd`, no network, 900 ticks):

| Workload | µs per match-tick | CPU per match at 30 Hz | Engine heap per match |
|---|---|---|---|
| 8 networked players (scripted inputs), 32 matches | 191 | 0.57 % of a core | 49 KB |
| 8 server-side bots (worst case), 32 matches | 309 | 0.93 % | 41 KB |

**Networked Arena Server, ENet, loopback** (`tools/loadtest/server_load.py`; one server process; 8-player matches; 30 s measured after 8 s warm-up; clients in separate processes on the same 4-vCPU host):

| Matches / clients | Server CPU (% of one core) | Server RSS | Tick p99 (all matches) | Client input→ack p99 | Snapshot loss | Down per client |
|---|---|---|---|---|---|---|
| 0 / 0 (idle) | 1.3 % | 101 MB | — | — | — | — |
| 1 / 8 | 2.5 % | 101.5 MB | 0.8 ms | 62 ms | 0.08 % | 3.47 KB/s |
| 8 / 64 | 7.7 % | 101.5 MB | 5.0 ms | 42 ms | 0 % | 3.47 KB/s |
| 16 / 128 | 13.6 % | 101.5 MB | 4.6 ms | 63 ms | 0.54 % | 3.46 KB/s |
| 32 / 256 | 24.8 % | 101.5 MB | 8.3 ms | 69 ms | 0 % | 3.47 KB/s |
| 64 / 512 | 50–52 % | 101.4 MB | 25–29 ms | 63–580 ms ⚠ | 0.06–9 % ⚠ | 3.38 KB/s |

Derived, measured values:
* **RAM per match:** below RSS resolution. The process stays at ~101 MB from 0 to 64 matches; the in-process measurement is ~49 KB of engine heap per match. **RAM per process ≈ 101 MB**, almost all of it engine baseline.
* **CPU per 8-player match:** ≈ **0.7 % of one 2.1 GHz Xeon core** including ENet I/O (slope 1→32 matches), plus a 1.3 % idle floor per process.
* **Bandwidth per 8-player match:** ≈ 27.8 KB/s server→clients and 3.6 KB/s clients→server at the ENet level, plus 28 B IP/UDP per packet (~34 packets/s per client) ≈ **0.3 Mbit/s per match**.
* **Maximum concurrent matches (measured):** **32 matches / 256 players per process with all quality metrics healthy.** At 64 matches the host was saturated by its own 8 load-generator processes. Two runs, with and without lowered client priority, gave contradictory client metrics, so **64+ is unproven**. A test with a separate load-generator machine is required (Phase 6) before any capacity above 32 matches/process is claimed.

## 6. Orchestration end-to-end (change A)

`tools/e2e/orchestration_e2e.py` against local Nakama 3.42.0 with the `arena` Go plugin:

| Step | Result |
|---|---|
| Two Arena Servers start (as a supervisor would) and self-register by heartbeat | Both `active` in `arena_fleet_status` |
| 8 users matchmake → `MatchmakerMatched` → least-loaded allocation → signed tickets → `match_ready` notifications | All 8 received `{host, port, slot, ticket}`; 166 ms from the matchmaker forming the match to the last notification |
| Clients connect over ENet with tickets; lazy match creation | All 8 playing (WELCOME + > 30 snapshots each) |
| Reconnect lookup `arena_get_active_match` | `active: true`, correct host/port, fresh 60 s ticket |
| `SIGKILL` the allocated Arena Server (crash) | Sweeper marked it dead; **all 8 players got `match_aborted {server_dead}` 12.9 s after the kill**; other server still `active` |
| Lookup after abort | `active: false` |
| Ticket interop | Go-signed tickets verify in GDScript and GDScript-signed tickets verify in Go; `MatchConfig` bytes are identical in both languages |

## 7. Architecture changes made in Phase 0

| Change | Type | Status |
|---|---|---|
| Gameplay transport = ENet (low-level `ENetConnection` instead of `SceneMultiplayer.send_bytes`) + DTLS | Decision requested by you after prototyping | **Recommended, needs your confirmation** |
| Orchestration fully specified: supervisor-started processes, heartbeat registry, least-loaded allocation, signed tickets with lazy creation, cleanup rules, crash sweeper | Requested change A | Done (doc 05 §2) |
| Validation allows dead ends and tactical traps within budgets (pocket depth/ratio, choke points, bait orbs, dynamic-state connectivity) | Requested change C | Done (doc 06) |
| Determinism test design + limitations | Requested change D | Done (doc 09 §2a) |
| Capacity and performance claims replaced with measured values | Requested change E | Done (docs 01, 05, 10) |
| In-house test runner instead of GUT | Minor (fewer dependencies; GUT not downloadable here) | Done |
| PRNG xoshiro128** (overflow-free in GDScript's int64) instead of PCG32; SHA-256 state hash instead of FNV-1a | Minor implementation detail | Done |
| Pinned versions: Godot 4.7.2, Nakama 3.42.0, Go 1.27.3 | Minor | Done |

## 8. Remaining risks

| Risk | Severity | Plan |
|---|---|---|
| Android determinism not yet executed on a device | High | Phase 1 exit criterion: `determinism_check.tscn` on a real ARM64 phone matches the golden file |
| Android client performance (sim, prediction, rendering) unmeasured | Medium | Phase 1–2: on-device benchmark scene |
| Capacity above 32 matches/process unproven; VPS CPU differs from the build host | Medium | Phase 6 load test with a separate load-generator machine on the target VPS type |
| Real mobile networks (bursty loss, handovers, carrier NAT) differ from the proxy model | Medium | Phase 6: test on real phones over 4G/5G and Wi-Fi↔cellular switches |
| Nakama Go plugins must be built with Nakama's exact Go toolchain and dependency versions | Medium | CI builds the plugin with the pinned toolchain; Docker build uses `nakama-pluginbuilder` of the same version |
| Fleet registry is in memory (single Nakama node) | Low (v1) | Phase 6: move to `arena.arena_server` with row locks |
| A crashed Arena Server loses its matches (no migration) | Low | Accepted for v1; snapshot-based resume possible later |
| DTLS certificate management (pinning vs public CA) | Low | Decide in Phase 6 (proposal: pin a fleet certificate in the client) |
| UDP-blocked networks unsupported | Low | WebSocket fallback transport post-launch (the abstraction is in place) |
| Engine-version coupling of golden hashes | Low | Upgrade checklist: re-run the suite on all platforms |
| CI not yet executed on GitHub; ARM64 runner availability for this repository unknown | Low | Check the first Actions run; the qemu job is the fallback |
| Trademark / IP | Medium (business) | Unchanged: codename only; original assets before release |

## 9. Exact next steps for Phase 1 (awaiting approval)

1. **Confirm transport:** ENet + DTLS (§4). If you prefer otherwise, Phase 1 is unaffected, because transport work starts in Phase 6.
2. **Android pipeline:** add Android export templates and SDK to CI, build a debug APK, run `scenes/determinism_check.tscn` on a real ARM64 phone, and match the golden file. This is a Phase 1 exit criterion.
3. **Complete core rules** in `src/core/` with tests for each:
   - ghost house and gate;
   - scatter/chase schedule with forced reversals;
   - cornering window;
   - lives, respawn and extra-life rules per mode;
   - bonus items;
   - contested-pickup rule (distance-to-centre, then RNG);
   - `Ruleset` and `MatchConfig` as versioned `.tres`/binary resources.
4. **Replay format v1:** versioned header (magic, SIM/GEN versions, config, level checksum), checkpoints, `ReplaySession` playback, and corrupt/tampered-replay tests.
5. **Invariant fuzzing:** a seeded random-input fuzzer over many seeds, checking actors on walkable tiles, monotonic items, score = sum of events, no pass-through. Short run per push, long run nightly.
6. **Bump `SIM_VERSION` to 2** and regenerate goldens once the rules above change behaviour; verify on x86_64, ARM64 and Android.
7. **Performance budget check:** on-device benchmark (sim tick for 8 pacs + 8 ghosts ≤ 1 ms on a mid-range phone).
8. **Watch the first GitHub Actions runs** and fix any environment differences.

Phase 1 exit criteria:
- All rules tested.
- Golden hashes identical on x86_64, ARM64 and Android.
- Fuzzer clean for 10 000 seeds.
- Replay round-trip and tamper tests pass.
- Device sim benchmark within budget.
