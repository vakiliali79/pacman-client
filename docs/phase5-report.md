# Phase 5 — Backend foundation: report

Plan: `phase5-plan.md` (approved 2026-12-05). One section per milestone. Everything listed as run was run in the cloud build container; nothing is deployed.

## 5.1 Compose stack — done

**Backend files:**
* `deploy/docker-compose.yml`, with four services in this order:
  1. `postgres` (16-alpine, volume `pgdata`, no host port);
  2. `nakama-migrate` (Nakama's own tables);
  3. `migrate` (schema `arena`);
  4. `nakama`.
* `deploy/nakama.Dockerfile`: the plugin is built with `nakama-pluginbuilder:3.42.0` and the server is `nakama:3.42.0`. Both use Go 1.27.3 and nakama-common v1.49.0; this was checked from the binaries' build info.
* `deploy/scripts/migrate.sh`: `up`, `down [N]` and `status`. Each migration runs in one transaction together with its `arena.schema_migration` row.
* `deploy/scripts/dev_up.sh`: `up`, `down` and `reset`. The first run creates the git-ignored `deploy/dev.env` with random secrets.
* `deploy/dev.env.example`.
* `local_stack.sh` (the no-Docker fallback) now also applies the `arena` migrations.

**Order change.** `docs/10-deployment-architecture.md` §3 now runs Nakama's migrations before ours, because the Phase 5 tables reference `public.users`.

**Exposure.**
* The API is bound to `127.0.0.1:7350`; `ARENA_BIND` widens it for a LAN phone, in development only.
* The console is on 127.0.0.1 only.
* PostgreSQL is not published to the host.

**Checks run:**

| Check | Result |
|-------|--------|
| `dev_up.sh` on an empty volume | Every service healthy. `nakama-migrate` applied 20 migrations; `migrate` brought `arena` to version 1; Nakama logged "arena module loaded" and "Startup done" |
| `GET /healthcheck` | 200 |
| `arena_fleet_status` with the runtime http_key | `[]` |
| Device authentication (`create=true`) | Session token returned |
| Server-only RPC called with a user session | Rejected: code 7, "server only" |
| `arena_get_active_match` with a user session | `{"active":false}` |
| PostgreSQL from the host on port 5432 | Connection refused (not published) |
| `down` then `up` | Data kept; `migrate` made no changes ("at version 1") |
| `migrate.sh status` from the host (the fallback path) | Version 1 |
| Go unit tests | Pass |

**Notes:**
* The build container reaches the Go module proxy through a TLS-intercepting proxy, so these runs used `ARENA_BUILD_CA`. A run without it failed at `go mod download`. On a normal machine, `dev_up.sh` needs no extra settings.
* The full migration up → down → up test belongs to 5.2.
