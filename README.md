# Pacman Arena — Game (Godot 4)

> Codename. The public title, characters and audio will be original (see RISK-8).

Godot 4 project for the Android client **and** the headless Arena Server (shared deterministic simulation core).
Backend (Nakama, PostgreSQL, deployment): [pacman-backend](https://github.com/vakiliali79/pacman-backend).

**Status: Phase 0 complete (foundations & risk spikes) — Phase 1 awaiting approval.** Results: [docs/phase0-report.md](docs/phase0-report.md).

## Running (Godot 4.7.2, see `.godot-version`)

```sh
godot --headless --import                                   # once, registers class_name scripts
godot --headless -s tests/run_tests.gd                      # all unit + determinism tests
godot --headless -s tools/determinism/run_suite.gd          # print cross-platform hash report
godot --headless -s tools/bench/sim_bench.gd                # simulation benchmark
godot --headless -s src/server/server_main.gd -- --transport=enet --port=7777 --secret=dev-secret --server-id=local-1
godot --headless -s tools/loadtest/client_swarm.gd -- --transport=enet --port=7777 --matches=1 --players=8 --duration=30   # 8-client swarm
python3 tools/nettest/compare_transports.py --help           # transport comparison (needs local Nakama for the socket)
godot                                                         # editor: offline prototype (1 human + 3 bots)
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
