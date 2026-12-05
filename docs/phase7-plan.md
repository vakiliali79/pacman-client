# Phase 7 — Accounts, Progression & Social: plan

* Branch `phase7-accounts-progression-social` in both repositories.
  * Client: from `9a88c0d`, the head of `phase6-visual-identity`. It contains the verified Phase 6 commit `df6f0db` plus one later commit that only records the user's phone check in the Phase 6 report.
  * Backend: from `89cfe06`, the Phase 5 backend commit (Phase 6 changed no backend code).
* **Numbering.** This is Phase 7 of the user's eight-phase roadmap. In `08-roadmap.md` (ten phases) the same work is the progression part of Phase 8 ("Stats, XP/levels, … replay upload + server verification, … achievements") plus the social item that the design puts on Nakama's friends. The table in `08-roadmap.md` is not renumbered (see "Roadmap numbering" below).

## 1. Audit

### What exists

| Area | Client | Backend |
|------|--------|---------|
| Sign-in | `NakamaService`: device sign-in with a random device id (`user://online/device.cfg`), stored session per server, refresh, re-sign-in, minimum-version check | Device auth hooks; profile row created after sign-in; minimum client version on sign-in and refresh |
| Google | Button behind `google_link` switch + build client id; both off | Audience check before Google auth and link; switched off (no OAuth client, D4) |
| Profile | `ProfileService`, profile screen (`online_menu.gd`): level, XP, display name edit | `arena.player_profile` (level, xp, xp_today, xp_day, cosmetics, country, settings); `profile_get`, `profile_update` (server-owned fields refused) |
| Remote config | `RemoteConfig` (features, min version) | `config_get`, static `config/remote_config.json` |
| Results | `MatchResult` (per slot: rank, score, items, deaths, ghosts, rivals); replays saved for every game (`user://replays`, last N kept) | none |
| Verification | `ReplayVerifier` (re-simulation; used by tests) | none (designed in `04-database-schema.md` §5) |
| Leaderboard UI | `leaderboard.gd`, the live in-match board (not an online leaderboard) | none |
| Online matches | Arena Server prototype (Phase 0) | Fleet, tickets, matchmaker hook (prototype; no real online matches yet) |
| Social | none | none (Nakama's friends exist, unused) |

### What is missing for "Accounts, Progression & Social"

* **Accounts:** keeping the account on a new or reinstalled phone (a reinstall makes a new account today); deleting the account from the app (`04` §6, and required by Google Play for apps that create accounts).
* **Progression:** XP from play, account level, daily XP cap, per-mode statistics, achievements (`03-game-design.md` §9, `04` tables `player_stats`, `achievement`, `player_achievement`). Nothing writes XP today.
* **Social:** friends (Nakama built-in, `04` §1, `01` "friends").

### The constraint that shapes the plan

All play is offline today: online matches are the roadmap's "Arena Server & online FFA", not built. The design rules are "never trust client scores" and "offline scores reach the server only via server re-simulation of a replay" (`00-requirements-and-risks.md`). So progression must come from **verified replays**, using the existing replay format and `ReplayVerifier`, as `04` §5 designs.

`ReplayVerifier` checks the inputs, the simulation and the scores. Bot inputs are recorded in the replay like the player's. So it does not prove the AI opponents were the real game AI: a modified client could record passive bots. Phase 7 therefore adds a **bot check**: the bots are deterministic (seeded by the match seed and slot), so the verifier recomputes every bot decision and requires it to match the recorded input. This is new code beside the verifier; the replay format and the simulation do not change.

## 2. Decisions

The user was asked about the three choices below and did not answer. The recommended option was taken in each case and can still be reversed.

* **D1 Trust model: server-verified replays.** A run gives XP, statistics and achievements only after a headless Godot verifier (same project, same core code) has re-simulated it. A client-reported model was the alternative, rejected because the numbers could never feed later leaderboards.
* **D2 Cross-device: one-time transfer code.** The old phone shows a code (10 characters, about 50 bits, valid 10 minutes, single use, only a hash stored). The new phone enters it, and its device is linked to the same account. It needs no third party and no personal data. Google linking stays as built in Phase 5, switched off until a Google OAuth client exists.
* **D3 Social: friends list.** Add by friend code (the account's fixed username), accept or decline, remove, block, and see friends' display name, level and per-mode statistics. No chat, parties, private rooms or online status: those need online matches or a realtime socket.

## 3. Scope

**In scope**
1. Run submission: the client queues each finished game it played (not autopilot, at least 30 s of play), stores the replay in an outbox and uploads it when online. Uploads are idempotent (client run id), and a replay can be submitted only once across all accounts (SHA-256).
2. Verifier worker: headless Godot (`src/server/verify_main.gd`) claims pending runs from Nakama over the server key, re-simulates them (replay check + bot check), and reports a verdict with the result it computed itself.
3. Progression on a verified verdict, in one database transaction:
   * XP: participation plus performance, with a daily cap;
   * account level from total XP;
   * per-mode statistics;
   * achievements with progress.
4. Accounts:
   * transfer code (create on the old phone, claim on the new phone);
   * account deletion with confirmation;
   * the local data that belongs to the account is cleared.
5. Social: friends through server RPCs over Nakama's friend system, with a cap on the list size; a friend's level and statistics are visible only to mutual friends.
6. Client UI: level and XP bar, statistics per mode, achievements, results waiting to sync, friends screen, account screen (move account, enter code, delete account).
7. Remote-config switches `progression`, `friends`, `account_transfer` so the client hides what a server does not offer.
8. Deployment kit for the verifier on the development server (not deployed).

**Out of scope** (roadmap Phase 8 and later): leaderboards, ratings, seasons, ranked queue, Daily Challenge, online matches, reconnection, cosmetics and their art, Google sign-in plugin, chat, parties, private rooms.

## 4. Milestones

| # | Milestone | Done when |
|---|-----------|-----------|
| 7.1 | Schema `0003_progression` | Migration test up → down → up passes; constraints checked |
| 7.2 | Go `progression` package: XP, levels, daily cap, statistics, achievements (pure functions) | Unit tests |
| 7.3 | Run RPCs: `run_submit`, `run_status`, `progress_get`; server-only `run_claim`, `run_verdict` | Unit + integration tests: idempotency, duplicate replay, size and rate limits, server-only checks, one transaction |
| 7.4 | Verifier worker (client repo): `RunVerifier` (replay + bot check + result), `verify_main.gd` | Client tests with real replays and tampered ones (passive bots, wrong scores); end-to-end against the local stack |
| 7.5 | Client run outbox and upload (`RunUploader`) | Tests with the fake backend: offline queue, retry, idempotency, cap, sign-in change |
| 7.6 | Accounts: transfer code, account deletion | Integration tests: progress follows the code to a second device; old codes, used codes and self-claims refused; deletion removes arena rows |
| 7.7 | Friends RPCs and UI | Integration tests: add, accept, list, remove, block, privacy (only mutual friends see statistics), cap |
| 7.8 | UI: progress, achievements, friends, account | UI tests; desktop captures against the local stack |
| 7.9 | Verification: full suites, Android build, docs, report | All criteria in §8 |

## 5. Changes

**Backend** (necessary because every Phase 7 feature stores or checks data on the server; the client is not trusted to do it):
* migration `0003_progression`;
* `internal/progression`;
* `rpc_runs.go`, `rpc_account.go`, `rpc_social.go`;
* remote-config switches;
* integration tests;
* `deploy/verifier.Dockerfile` and a compose service for the development server.

The existing RPCs, hooks and the Phase 5 schema are unchanged.

**Client**:
* `src/server/run_verifier.gd`, `src/server/verify_main.gd`;
* `src/online/run_uploader.gd`, `progress_service.gd`, `social_service.gd`, `account_service.gd`;
* new screens under `src/ui/`;
* one hook where a finished game is handed to the uploader.

No change to `src/core`, `src/ai`, `src/levelgen`, the simulation, the replay format or the graphics.

## 6. Database (`0003_progression`)

Follows `04-database-schema.md` §3, with these differences (documented in `04`):
* `single_player_run` accepts the modes played offline today (`classic`, `arena`, `large_arena`) and has no `daily_day` yet (Daily Challenge is Phase 8). It also stores the client run id, the bots' skill, the verified result and the XP awarded.
* `replay` has a unique SHA-256.
* `audit_event` has no link to `arena.match` yet (that table arrives with online matches).
* New `account_transfer` (code hash, user, expiry, use).
* `achievement` rows are seeded by the migration.

Every table references `public.users` with `ON DELETE CASCADE`, so deleting the account removes it.

## 7. Security, offline, compatibility

**Ownership**
* Every user RPC takes the user from the session and never from the payload.
* Results are written only by the verifier's server-only call (runtime HTTP key); user sessions are refused there.
* XP and statistics come only from the verifier's re-simulation; the claimed score is stored for audit only.

**Abuse**
* Limits: replay ≤ 256 KB; 30 submissions per hour; 100 pending runs per user; daily XP cap.
* A replay is accepted once, across all accounts.
* Rejections are written to `audit_event`.
* Transfer codes are hashed, expire after 10 minutes and are single use.
* At most 10 claim attempts per account per hour.
* A claim requires the new phone's account to be empty (no XP, no runs, no friends, no other login), so no progress is ever lost by a claim.

**Known limit:** re-simulation proves a run is a legal game against the real AI, not that a human played it. The daily cap bounds what botting earns.

**Offline and reconnection**
* Games are played and queued with no network.
* The outbox (at most 50 runs) uploads in order when signed in, retries with back-off, and survives app restarts.
* A run already known to the server is not counted twice.

**Compatibility**
* Phase 5 and 6 clients keep working against the new server: no existing RPC changes, and the minimum client version stays 0.5.0.
* The new client hides each feature when its remote-config switch is absent, so it also works against the old server.
* Only runs of the current simulation version are queued.
* The migration is additive and has a down step.

## 8. Acceptance criteria

**Automated**
* Go `vet` and unit tests pass.
* Migration test (0 → 3 → 0 → 3, schema diff, constraints) passes.
* Integration tests against the local stack (Nakama + PostgreSQL + verifier) cover:
  * submit, verify, XP, level, statistics and achievements;
  * idempotency and duplicates;
  * a tampered replay rejected;
  * server-only checks;
  * the transfer code across two devices;
  * deletion;
  * friends and privacy;
  * the old RPCs unchanged.
* The full client suite passes (all existing tests plus the new ones).
* The Android debug APK exports and verifies.

**Real device** (by the user; documented in the report)
1. Play offline, then go online: the results sync and XP appears.
2. Move the account to a second phone (or reinstall) with a code.
3. Add a friend from a second account.
4. Delete a test account.

## 9. Roadmap numbering

The user's eight-phase roadmap is the plan of record. `08-roadmap.md` keeps its ten-phase table; its status line records which user phase covers which roadmap items. No phase scope is changed.
