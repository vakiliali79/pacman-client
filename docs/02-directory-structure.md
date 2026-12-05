# 02 — Project Directory Structure

Status: **Approved (review of 2026-12)**

Two repositories (AD-9):

* **`pacman-client`** — the Godot project. Builds three artifacts from one codebase: the Android app, the headless Arena Server (Linux), and test runs.
* **`pacman-backend`** — Nakama Go module, SQL migrations, Nakama config, deployment and ops tooling.

## 1. `pacman-client`

```
pacman-client/
├── project.godot
├── export_presets.cfg              # Android (client), Linux dedicated server, (desktop debug)
├── .godot-version                  # pinned engine version used by CI
├── .gitattributes / .gitignore     # LFS for audio/large art; ignore .godot/, builds/
├── README.md
├── docs/                           # these design documents
│
├── src/
│   ├── core/                       # DETERMINISTIC SIMULATION — no Nodes, no floats in state
│   │   ├── math/                   # fixed_point.gd, dir.gd, pcg32.gd, hash.gd (FNV-1a 64)
│   │   ├── grid/                   # level_data.gd, tile.gd, junction_graph.gd, distance_field.gd
│   │   ├── state/                  # sim_state.gd, pac_state.gd, ghost_state.gd, item_state.gd
│   │   ├── sim/                    # simulation.gd, movement.gd, collisions.gd, pickups.gd
│   │   ├── rules/                  # ruleset.gd (Resource), scoring.gd, match_config.gd
│   │   ├── modes/                  # game_mode.gd (base), classic.gd, arena_ffa.gd,
│   │   │                           # team_arena.gd, last_pac_standing.gd, daily.gd
│   │   ├── controllers/            # controller.gd, input_controller.gd, scripted_controller.gd
│   │   ├── events/                 # sim_event.gd + event types
│   │   ├── io/                     # snapshot codec, input_frame.gd, replay.gd
│   │   └── version.gd              # SIM_VERSION, GEN_VERSION, PROTOCOL_VERSION
│   │
│   ├── levelgen/                   # depends on core/ only
│   │   ├── level_spec.gd
│   │   ├── level_generator.gd      # pipeline orchestration + retries
│   │   ├── stages/                 # lattice.gd, block_packer.gd, symmetry.gd, ghost_house.gd,
│   │   │                           # tunnels.gd, repair.gd, placement.gd
│   │   ├── validators/             # connectivity.gd, dead_ends.gd, bridges.gd, open_areas.gd,
│   │   │                           # loops.gd, corridors.gd, spawn_fairness.gd, pellets.gd
│   │   ├── difficulty_curve.gd     # level index -> LevelSpec + Ruleset modifiers
│   │   └── fallback/               # curated original mazes (.tres) used if retries exhausted
│   │
│   ├── ai/                         # depends on core/ only
│   │   ├── pathing/                # bfs.gd, multi_source_bfs.gd, junction_search.gd
│   │   ├── ghosts/                 # ghost_brain.gd, personalities/*.gd, coordinator.gd
│   │   └── bots/                   # pac_bot_controller.gd, utility_eval.gd, bot_profile.gd
│   │
│   ├── session/                    # wires core + input + net + view
│   │   ├── game_session.gd         # base: fixed-tick accumulator, event fan-out
│   │   ├── local_session.gd
│   │   ├── online_client_session.gd
│   │   └── replay_session.gd
│   │
│   ├── net/                        # gameplay networking (client + server shared)
│   │   ├── protocol/               # messages.gd, codec.gd (StreamPeerBuffer), quantize.gd
│   │   ├── transport/              # transport.gd, enet_transport.gd, ws_transport.gd (later)
│   │   ├── prediction/             # predictor.gd, reconciler.gd, interpolator.gd
│   │   └── link_conditioner.gd     # artificial latency/jitter/loss for testing
│   │
│   ├── online/                     # Nakama meta-game (client only)
│   │   ├── nakama_service.gd       # session, socket, refresh tokens
│   │   ├── matchmaking_service.gd
│   │   ├── profile_service.gd, leaderboard_service.gd, replay_upload_service.gd
│   │   └── reconnect_service.gd    # persisted active-match record
│   │                               # Phase 5.6 as built: online.gd (entry point, server choice), nakama_service.gd,
│   │                               # nakama_backend.gd / online_backend.gd, profile_service.gd, remote_config.gd,
│   │                               # server_profile.gd, session_token.gd, client_version.gd; Nakama client vendored
│   │                               # in addons/com.heroiclabs.nakama (VENDORED.md)
│   │
│   ├── server/                     # Arena Server only (excluded from Android export)
│   │   ├── server_main.gd          # entry when OS.has_feature("dedicated_server")
│   │   ├── match_host.gd           # one ENet host, routes peers -> matches, steps all matches
│   │   ├── server_match.gd         # authoritative match wrapper around Simulation
│   │   ├── ticket_verifier.gd      # HMAC verification
│   │   ├── nakama_backchannel.gd   # heartbeat, result reporting, spool-to-disk retries
│   │   └── replay_verifier.gd      # single-player replay verification worker
│   │
│   ├── input/                      # touch_input_router.gd, swipe_recognizer.gd, virtual_dpad.gd
│   ├── view/                       # maze_renderer.gd, pellet_field.gd, actor views, fx/, camera/
│   ├── ui/                         # screens/ (main_menu, mode_select, lobby, hud, results,
│   │                               # profile, leaderboards, settings), widgets/, theme/
│   └── app/                        # autoloads: app.gd, scene_router.gd, settings.gd,
│                                   # save_data.gd, services.gd, log.gd, platform_android.gd
│
├── scenes/                         # .tscn files, mirroring src/ (view, ui, app)
├── assets/
│   ├── art/ (sprites, atlases), shaders/, fonts/, audio/ (sfx, music), themes/
│   └── data/                       # rulesets/*.tres, difficulty/*.tres, bot_profiles/*.tres
├── addons/
│   ├── com.heroiclabs.nakama/      # official Nakama Godot SDK (pinned)
│   └── gut/                        # DEV ONLY, excluded from all exports
├── tests/
│   ├── unit/ (core, levelgen, ai, net codec)
│   ├── determinism/ (golden replays + expected hashes)
│   ├── generator/ (seed sweeps, golden checksums)
│   ├── integration/ (headless server + headless clients over loopback)
│   ├── soak/ (bot-only long runs)
│   └── run_tests.gd / run_sweep.gd # CLI entry points for CI
├── tools/                          # fuzz/ (invariant fuzzer runners), android/ (adb device-test script), device/ (desktop device-test runner), bench/
│                                   # ui/ (UI flow smoke test + screenshots)
│                                   # Phase 2 as built: src/game/ (GameSession, GameSetup, GameSettings), src/view/ (layers, Interp, Palette),
│                                   # src/ui/ (main menu, game screen, HUD, overlays, perf test), src/input/ (SwipeInput, DPad), src/audio/ (Sfx),
│                                   # src/levelgen/ (ClassicMazes, LevelCatalog), src/diagnostics/ (suites, fuzzer, benchmarks, PerfProbe), tests/integration/
└── .github/workflows/              # ci.yml (tests), android.yml (APK/AAB), server.yml (image)
```

Export filters:
* **Android preset:** excludes `tests/**` (except `tests/determinism/golden/*.json`, packed for the on-device determinism check), `tools/**`, `docs/**`, `results/**`, `build/**`. `src/server/**` is still packed (a few KB of scripts; the APK size is the engine for two ABIs).
* **Linux dedicated server preset** ("Export as dedicated server", feature `dedicated_server`): excludes `src/ui/**`, `src/view/**`, `src/input/**`, `src/online/**`, `assets/art/**`, `assets/audio/**`, `addons/**`.

## 2. `pacman-backend`

```
pacman-backend/
├── README.md
├── docs/
│   ├── 04-database-schema.md
│   └── 10-deployment-architecture.md
├── nakama/                          # Go runtime module (built with nakama-pluginbuilder)
│   ├── go.mod / go.sum              # Go version + nakama-common version pinned to Nakama release
│   ├── main.go                      # InitModule: registers RPCs, hooks, matchmaker, schedulers
│   ├── internal/
│   │   ├── auth/                    # before/after auth hooks, name validation, account linking
│   │   ├── matchmaking/             # queues, MatchmakerMatched hook, private lobbies
│   │   ├── fleet/                   # arena server registry, heartbeat, allocation
│   │   ├── tickets/                 # HMAC tickets, active match lookup (reconnect)
│   │   ├── results/                 # result ingestion (idempotent), validation
│   │   ├── ratings/                 # OpenSkill implementation + tests
│   │   ├── stats/                   # aggregation
│   │   ├── leaderboards/            # creation at init, write paths (server only)
│   │   ├── replays/                 # upload, verification queue, verdict handling
│   │   ├── seasons/, daily/         # scheduled jobs
│   │   ├── config/                  # remote config, min client version
│   │   ├── db/                      # queries over the "arena" schema
│   │   └── security/                # HMAC, rate limits
│   └── *_test.go
├── migrations/                      # 0001_init.up.sql / .down.sql ... (arena schema only)
├── config/
│   ├── nakama.yml                   # non-secret config
│   └── nakama.secrets.env.example
├── deploy/
│   ├── docker-compose.yml           # postgres, nakama, arena-server, caddy (+ monitoring profile)
│   ├── nakama.Dockerfile            # pluginbuilder stage -> nakama image
│   ├── caddy/Caddyfile
│   ├── monitoring/ (prometheus.yml, grafana dashboards) # optional profile
│   ├── scripts/ (backup.sh, restore.sh, migrate.sh, deploy.sh, healthcheck.sh)
│   └── systemd/ (pacman-arena.service, backup timer)
├── tools/
│   └── loadtest/                    # Go: N fake clients (Nakama + ENet) for load tests
└── .github/workflows/               # ci.yml (go test, migration test), image.yml
```

## 3. Naming conventions

* GDScript: `snake_case.gd` files, `PascalCase` `class_name`, statically typed everywhere (`var x: int`), signals in past tense (`pellet_eaten`).
* One class per file. Constants `UPPER_SNAKE`.
* SQL: `snake_case`, plural-free table names in schema `arena`, `*_at timestamptz`.
* Branches: `feature/…`, `fix/…`; Conventional Commits.
