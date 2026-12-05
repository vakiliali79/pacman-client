# Pacman Arena — Game (Godot 4)

> Codename. The public title, characters and audio will be original (see RISK-8).

Godot 4 project for the Android client **and** the headless Arena Server (shared deterministic simulation core).
Backend (Nakama, PostgreSQL, deployment): [pacman-backend](https://github.com/vakiliali79/pacman-backend).

**Status: Phase 2 implemented — playable offline Classic and Arena vs AI on top of the unchanged sim v2 core; 60 FPS verified on the test phone (Xiaomi 2312DRA50G: 59.7 / 59.9 FPS); stabilisation pass done (NPC navigation fixed, Performance test no longer injects OS-level touches, build 0.2.2-phase2); battery and stability checks pending — see [docs/phase2-report.md](docs/phase2-report.md) and the [device checklist](docs/phase2-device-checklist.md). Phase 3 (Arena `large_timed`: 180 s, large map with camera follow and minimap, `SIM_VERSION` 3) design approved — [docs/phase3-design.md](docs/phase3-design.md); implementation not started.** Phase 1 (approved, real-device run passed): [docs/phase1-report.md](docs/phase1-report.md). Phase 0: [docs/phase0-report.md](docs/phase0-report.md). GitHub Actions is blocked by an account billing lock; all results come from local runs.

![Classic gameplay](docs/images/phase2/05_classic_power_up.png)

## Running (Godot 4.7.2, see `.godot-version`)

```sh
godot --headless --import                                   # once, registers class_name scripts
godot --headless -s tests/run_tests.gd                      # all unit, integration and determinism tests
godot --headless -s tools/ui/ui_flow.gd                     # UI flow smoke test (menus, play, pause, level clear, game over)
xvfb-run -s "-screen 0 1280x1280x24" godot --rendering-driver opengl3 --resolution 720x1280 -s tools/ui/ui_flow.gd -- --shots=docs/images/phase2   # + screenshots
godot --headless -s tools/determinism/run_suite.gd          # print cross-platform hash report
godot --headless -s tools/bench/sim_bench.gd                # multi-match server benchmark
godot --headless -s tools/device/run_device_tests.gd        # device test plan on desktop (determinism, replays, fuzz, 8+8 benchmark)
GODOT=godot python3 tools/fuzz/run_parallel.py --seeds 10000 # invariant fuzzer
godot --headless -s tools/fuzz/debug_seed.gd -- <seed> <tick>   # dump actors around a fuzz violation
godot --headless --export-debug "Android" build/android/pacman-arena-phase2-debug.apk
tools/android/run_device_tests.sh                           # install + run device tests over adb (docs/android-device-testing.md)
tools/android/run_perf_test.sh                              # install + run the frame-rate test over adb
godot --headless -s src/server/server_main.gd -- --transport=enet --port=7777 --secret=dev-secret --server-id=local-1
godot --headless -s tools/loadtest/client_swarm.gd -- --transport=enet --port=7777 --matches=1 --players=8 --duration=30   # 8-client swarm
python3 tools/nettest/compare_transports.py --help           # transport comparison (needs local Nakama for the socket)
godot                                                         # run the game: main menu → Classic / Arena vs AI / Settings / Performance test / Device tests
```


## Design documents

| # | Document |
|---|----------|
| 00 | [Requirements analysis & technical risks](docs/00-requirements-and-risks.md) |
| 01 | [Software architecture](docs/01-software-architecture.md) |
| 02 | [Directory structure (both repos)](docs/02-directory-structure.md) |
| 03 | [Game design](docs/03-game-design.md) |
| 04 | [Database schema](https://github.com/vakiliali79/pacman-backend/blob/ccr-164bdcad-2r3scs/docs/04-database-schema.md) *(backend repo)* |
| 05 | [Multiplayer architecture](docs/05-multiplayer-architecture.md) |
| 06 | [Procedural level generation](docs/06-level-generation.md) |
| 07 | [AI architecture](docs/07-ai-architecture.md) |
| 08 | [Development roadmap](docs/08-roadmap.md) |
| 09 | [Testing strategy](docs/09-testing-strategy.md) |
| 10 | [Deployment architecture](https://github.com/vakiliali79/pacman-backend/blob/ccr-164bdcad-2r3scs/docs/10-deployment-architecture.md) *(backend repo)* |
