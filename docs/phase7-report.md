# Phase 7 — Accounts, Progression & Social: report

* Branch `phase7-accounts-progression-social` in both repositories.
  * Client: from `9a88c0d`, which contains the verified Phase 6 commit `df6f0db`.
  * Backend: from `89cfe06`.
* Plan: `phase7-plan.md`.
* Build: 0.7.0 (version code 11). The server's minimum client version stays 0.5.0.
* Nothing is deployed, merged or released. Phase 8 is not started.

## Decisions taken on the user's behalf

The user was asked about these three choices and did not answer. The recommended option was taken each time, and each can still be reversed (`phase7-plan.md` §2):
* **D1:** progression comes only from replays the server has re-simulated.
* **D2:** a phone moves to another phone with a one-time transfer code. Google linking stays switched off.
* **D3:** social means a friends list only: no chat, no parties, no online status.

## What was built

| # | Milestone | Where | Tests |
|---|-----------|-------|-------|
| 7.1 | Migration `0003_progression`:<br>• `player_stats`, `replay`, `single_player_run`, `achievement` (8 seeded), `player_achievement`, `audit_event`, `account_transfer`;<br>• every table cascades on account deletion | backend `migrations/` | migration test: 0 → 3 → 0 → 3 identical; constraints checked |
| 7.2 | XP, levels (max 100), daily cap 1500, per-mode statistics, achievements | backend `internal/progression` | Go unit tests |
| 7.3 | Run queue:<br>• `run_submit`, `run_status`, `progress_get`;<br>• server-only `run_claim`, `run_verdict`;<br>• the verdict is applied in one transaction | backend `internal/runs`, `rpc_runs.go` | Go unit tests; integration tests |
| 7.4 | Verifier: `RunVerifier` (replay check, bot check, the mode's own level, result) and the headless worker `verify_main.gd` | client `src/server/` | 5 client tests; end-to-end check |
| 7.5 | Run outbox: offline queue of at most 50, retry with back-off, idempotent run ids, survives restarts | client `run_uploader.gd` | 5 client tests (with `phase7_online_test.gd`) |
| 7.6 | Accounts:<br>• transfer code (10 characters, 10 minutes, single use, only the hash stored);<br>• account deletion with typed confirmation | backend `internal/account`, `rpc_account.go`; client `account_service.gd` | integration tests; end-to-end check |
| 7.7 | Friends: invite by friend code, accept, remove, block, at most 100; a friend's level and statistics only for mutual friends | backend `rpc_social.go`; client `social_service.gd` | integration tests; end-to-end check |
| 7.8 | Screens:<br>• profile links to Progress, Friends and Account;<br>• level bar, results waiting to sync, statistics per mode, achievements;<br>• friends list and profile;<br>• transfer code, enter code, delete account | client `meta_menu.gd`, `online_menu.gd`, `main_menu.gd` | 4 UI tests; 9 desktop captures |
| 7.9 | Verifier container for the development stacks:<br>• Godot 4.7.2 pinned by SHA-256;<br>• the client checkout as a build context;<br>• a compose file to add it to a stack | backend `deploy/verifier.Dockerfile`, `docker-compose.verifier.yml`, `scripts/verifier_build.sh` | built and run against the local stack |

The remote-config switches `progression`, `friends` and `account_transfer` are on. The client hides each feature when its switch is absent, so the new client also works against the Phase 5 server.

**XP rules:**
* 20 XP for playing a run.
* Classic adds `min(score / 100, 150)` plus `min(10 × (level − 1), 100)`.
* Arena modes add 40 for a win, or 20 for a top-3 place, with at least 2 players. They also add `min(score / 200, 60)`.
* The daily cap is 1500 XP per UTC day.
* A run shorter than 900 ticks (30 s) is verified but earns nothing (`too_short`).

## Results (measured on this machine)

| Check | Result |
|-------|--------|
| Go `vet` (with and without the `integration` tag) and unit tests | pass (10 packages) |
| Migration test | passes: versions 0..3, up → down → up identical, Nakama tables untouched, Phase 7 constraints hold |
| Integration tests against the local stack | 22 pass (12 earlier, 10 for Phase 7) |
| Client suite | 231 pass (217 earlier plus 14 new), 0 fail |
| End-to-end check (`tools/phase7/e2e_check.gd`): real stack, real verifier process | **19 of 19 pass** (`results/phase7/e2e_check.json`) |
| The same check with the verifier container also running | 19 of 19 pass; the container and the separate verifier process shared the queue, with no run processed twice |
| Android APKs | both export and verify with `apksigner` (below) |
| `src/core`, `src/ai`, `src/levelgen`, the simulation, the replay format, the graphics | unchanged since `9a88c0d` |

**The end-to-end check covers:**
* real games are queued and uploaded;
* the verifier verifies them, and XP, level, statistics and an achievement appear;
* a forged replay, which is consistent but has passive bots, is rejected as `bot_mismatch`;
* a transfer code moves the account and its progress to a second device, which keeps it after an app restart;
* a friend invite is sent and accepted, and the friend's profile is visible;
* the account is deleted, the device gets a new empty account, and the deleted account leaves its friends' lists.

**Verifier speed (this machine, not a server):**
* about 2.7 s to re-simulate a 2400-tick Large Arena run with 7 bots;
* 0.1 to 2.1 s per run inside the container.

Server capacity has not been measured.

**APKs (debug):**

| APK | Size | SHA-256 |
|-----|------|---------|
| `build/android/pacman-arena-0.7.0-phase7.apk` (preset "Android") | 58.8 MB | `c1d46d75…c356e` |
| `build/android/pacman-arena-0.7.0-dev-http.apk` (preset "Android Dev HTTP", for the development server by IP) | 164.7 MB | `32240b04…367f4` |

The Dev HTTP APK is large because the Gradle debug build keeps unstripped engine libraries. The Phase 5 Dev HTTP APK was the same.

**No phone figures.** Nothing in this report was measured on a phone.

## Security and ownership

* Every user RPC takes the user from the session, never from the payload.
* Only the server-key RPCs `run_claim` and `run_verdict` write results; a user session is refused there (integration test).
* XP and statistics come only from the verifier's own re-simulation. The score the client claims is stored for audit only.
* **Limits:**
  * a replay is at most 256 KB, and is accepted only once across all accounts;
  * 30 runs per hour and 100 pending runs per user;
  * 10 transfer codes per hour, and 10 failed code entries per hour;
  * 5 devices per account, 100 friends.
* Rejected runs, failed code entries and devices added by a code are written to `audit_event`.
* A transfer claim needs the new phone's account to be empty, so a claim never discards progress.
* Account deletion needs the typed confirmation "DELETE". Every `arena` row goes with the account.

## Known limits and open items

* **Botting.** Re-simulation proves that a run is a legal game against the real game AI. It does not prove that a person played it. The daily cap limits what an automated player can earn.
* **Difficulty.** The player chooses the bots' skill and the difficulty. Progression accepts Easy, Normal and Hard. Leaderboards will accept Normal only, as `04-database-schema.md` §5 says.
* **Replay retention.** Replays get a 30-day expiry date, but no purge job exists yet.
* **Friend codes.** A friend code is the account's fixed Nakama username: random and mixed case. Entering one is case-sensitive.
* **Online status.** None, because there is no realtime socket.
* **Verifier.** The verifier is not deployed. Without it, runs stay pending and the client shows them as waiting to sync.
  * To deploy it on the development server: `deploy/scripts/verifier_build.sh`, then `docker compose … -f deploy/docker-compose.verifier.yml up -d verifier` (backend README).
  * Rebuild it whenever `SIM_VERSION` changes.
* **CI.** GitHub CI is still blocked by the account's billing lock. All tests here ran locally.

## Real-device check (for the user)

1. Update the development server (193.5.44.49) to this backend branch:
   ```sh
   deploy/scripts/dev_up.sh devip
   deploy/scripts/verifier_build.sh <client checkout>
   docker compose -f deploy/docker-compose.yml -f deploy/docker-compose.devip.yml -f deploy/docker-compose.verifier.yml up -d verifier
   ```
   The migration 0003 runs automatically.
2. Install `pacman-arena-0.7.0-dev-http.apk`.
3. **Play offline, then go online.**
   * With the phone offline, play one Classic or Arena game of at least 30 s.
   * Go online and open Online → Progress.
   * The game appears as waiting, then as verified with XP. The level bar moves.
4. **Move the account to a second phone.**
   * On the first phone, open Online → Account → "Get a transfer code".
   * On a second phone, or after a reinstall, open Online → Account, enter the code, and tap "Use code".
   * The level and the statistics of the first phone appear.
5. **Add a friend.**
   * From a second account, open Online → Friends and enter the first account's friend code ("Copy code" on the first phone).
   * Accept on the first phone.
   * Each phone can now open the other's profile.
6. **Delete a test account.**
   * Open Online → Account → "Delete account", type DELETE, and tap "Delete permanently".
   * The app gets a new, empty account, and the old one disappears from its friends' lists.

Please also report anything that feels slow or unclear on the new screens.
