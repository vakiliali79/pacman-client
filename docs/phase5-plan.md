# Phase 5 — Backend foundation: plan

Status: **Approved 2026-12-05 (plan and D1–D5, D5 as clarified below). 5.1–5.8 done (`phase5-report.md`); open item: the phone run against a development VPS (D5).** Phase 4 is closed (build 0.4.1, `phase4-report.md`). Scope comes from `08-roadmap.md` Phase 5. The existing design is in `01-software-architecture.md` §6, `02-directory-structure.md` and the backend repo's `docs/04-database-schema.md`.

**Scope (roadmap):** Nakama + PostgreSQL via compose; Go module; `arena` schema migrations; device auth + Google linking; profile RPCs; remote config & min version; client `online/` services; settings for server selection (dev/prod).

**Exit (roadmap):** the client signs in, edits its profile and survives a token refresh; Go unit tests and a migration up/down test in CI.

**Out of scope:** Arena Server online play, matchmaking queues, results, ratings, leaderboards and replay upload (Phases 6–8). No deployment to any VPS. No merge.

## Starting point

* **Backend (`510dd2a`):**
  * Go module `nakama/` with `fleet`, `matchcfg` and `tickets` and their unit tests.
  * Server-only RPCs and the matchmaker hook.
  * `migrations/0001_init` (schema `arena` and `arena.schema_migration` only).
  * `deploy/scripts/local_stack.sh` runs Postgres and Nakama without Docker.
  * No compose file and no `migrate.sh` yet.
* **Client:** `src/online/` is empty. `src/net/` holds the ticket, protocol and transport code from Phase 0.
* **Environment:** Docker, psql, Go and a Nakama source build are available in the build container. GitHub Actions is blocked by billing, so the "in CI" checks are workflow files plus local runs.

## Milestones

Each milestone ends with a commit, a report section, and a short check-in.

| # | Milestone | Deliverable | Done when |
|---|-----------|-------------|-----------|
| 5.0 | Plan | This document | Approved |
| 5.1 | Compose stack | `deploy/docker-compose.yml` (postgres, migrate, nakama with the `arena` plugin); `deploy/scripts/migrate.sh`; dev config and secrets example; `local_stack.sh` kept for no-Docker use | `docker compose up` gives a healthy Nakama with the plugin loaded; the existing RPCs answer |
| 5.2 | Migrations | `0002_player_profile` (up/down) per `04-database-schema.md` §3 profile table, plus remote-config storage if D3 picks a table; migration test script (up → down → up on an empty DB, schema diff check) | The test passes locally; it is wired into the CI workflow |
| 5.3 | Auth hooks | Go `auth` package: after-device-auth creates the profile row (idempotent); display-name validation (length, charset, reserved words) on account update; Google link allowed, unlink guarded so an account keeps one login | Go unit tests; integration test against the local stack |
| 5.4 | Profile RPCs | `profile_get`, `profile_update` (display name, equipped cosmetics from the unlocked set, country, synced settings, size limits); transactional writes; user-session only | Unit + integration tests, including rejected bad input and server-only RPCs still refusing user sessions |
| 5.5 | Remote config & min version | `config_get` RPC (feature flags, `min_client_version`, sim version); client blocks play online below the minimum and shows an update message | Tests on both sides; offline play is never blocked |
| 5.6 | Client `online/` services | `nakama_service.gd` (device auth, session storage, refresh before expiry, retry on refresh failure), `profile_service.gd`, `config_service.gd`; Nakama client per D2 | Headless tests against a fake server; integration test against the local stack, including a forced refresh |
| 5.7 | UI & server selection | Profile screen (view/edit name), sign-in status, Settings entry for server (dev/prod/custom URL in debug builds only); Google link button per D4 | Manual run on desktop against the local stack; APK builds and signs |
| 5.8 | Verification | Exit checks run end to end on the local stack; Go unit tests and migration test; CI workflow files; Phase 5 report; device run of the APK against a dev server, if one is reachable (D5) | Report written; exit criteria marked met or not met with evidence |

## Decisions needing approval

* **D1: Compose and `local_stack.sh`.** The roadmap names compose. I propose compose as the main dev stack and keeping `local_stack.sh` for machines without Docker. Both stacks use the same migrations and plugin build.
* **D2: Nakama client on Godot.** Option (a): the official Nakama Godot addon pinned under `addons/`; it is Godot 4 compatible, but the version must be checked against 4.7.2. Option (b): a small in-house HTTP/WebSocket client that covers only auth, refresh and RPC. I recommend (a) if it runs cleanly on 4.7.2 headless and on Android, and (b) otherwise. I will report the check before committing to either.
* **D3: Remote config storage.** Option (a): a static YAML/env file read at module init (a restart to change). Option (b): an `arena.remote_config` table (editable without a restart). I recommend (a) for Phase 5; (b) can come with ops tooling in Phase 10.
* **D4: Google linking.** This needs a Google Cloud OAuth client and a Play Services sign-in plugin on Android, which I cannot create or test from here. I propose to build and unit-test the server side, and to put the client button behind a flag that stays off until you provide a client ID. The exit criteria cover device auth only. Without a real Google account test, Google linking would be reported as "implemented, not verified".
* **D5: Device test (approved as clarified).** Phone testing is not postponed to Phase 6. When the backend is ready (5.7–5.8), real Android connectivity is tested against a separate **development** VPS or environment, never production. On it, PostgreSQL and internal services (Nakama console, gRPC, database) are not reachable from the internet; only the Nakama API is exposed, behind TLS. Setting that host up is the user's step; the repository provides the dev-VPS compose override and checklist.
* **Approved choices for D1–D4:** D1 compose primary, `local_stack.sh` fallback. D2 check the official addon on 4.7.2 first; a small custom client if it is incompatible or unreliable; no unnecessary dependencies. D3 static file. D4 server-side Google linking; client button behind a feature switch, off until valid Google credentials exist.

## Rules carried over

* Classic, the Arena modes, sim versions 2–4 and the v4 golden are not touched. Offline play never depends on the backend.
* Nakama's own tables are never altered; our migrations touch only `arena`.
* No secrets in the repositories; dev secrets come from an example file.
* No results are fabricated. Anything not run is reported as not run.
