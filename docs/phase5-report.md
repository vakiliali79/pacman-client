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

## 5.2 Migrations — done

**Backend files:**
* `migrations/0002_player_profile` (up/down): the profile table exactly as in `04-database-schema.md` §3. No remote-config table, because D3 chose a static file.
* `deploy/scripts/migration_test.sh`. It uses its own compose project and a throwaway volume, so the dev stack is untouched. It applies Nakama's migrations first, then the `arena` migrations.
* The CI `migrations` job now builds the image and runs this script. The old job applied raw SQL without Nakama's tables and would have failed on the `public.users` foreign key. CI is still blocked by billing, so the job has not run on GitHub.

**What the test checks:**
* up to version 2;
* down one step at a time to 0, checking the version after each step;
* schema `arena` is gone at version 0;
* Nakama's 20 tables are unchanged;
* up again gives a schema dump identical to the first;
* `player_profile` defaults, the foreign key to `public.users`, `CHECK xp >= 0` and `ON DELETE CASCADE`.

**Result:** passed locally ("versions 0..2, up -> down -> up identical, Nakama tables untouched (20), profile constraints hold"). The dev stack was then migrated from 1 to 2 with `migrate`.

## 5.3 Auth hooks — done

**Backend changes:**
* New package `nakama/internal/auth` (pure functions with unit tests) and `nakama/hooks_auth.go`, registered in `InitModule`.
* **Profile creation.** After device or Google authentication, the hook inserts the `arena.player_profile` row with `ON CONFLICT DO NOTHING`. Accounts created before this hook get their row from `profile_get` (5.4).
* **Display names**, checked before every account update:
  * 3–20 characters;
  * letters of any script, digits, space, `_`, `-` and `.`, with at least one letter;
  * no leading or trailing space and no double spaces;
  * no zero-width or control characters;
  * no reserved staff words (admin, moderator, system, official, nakama, support).
  The name is accepted or refused, never rewritten.
* **Usernames** cannot be changed by clients; players set a display name instead.
* **Google sign-in and linking.** The ID token's `aud` must be one of `ARENA_GOOGLE_CLIENT_IDS`. When that list is empty, which is the default, Google is switched off (code 9). A token for another app is refused with code 7. Nakama does the rest of the token verification.
* **Unlinking the last login method** is refused by Nakama itself, so no hook was needed; the integration test covers it.
* `dev_up.sh` now generates random values only for `*_KEY`, `*_PASSWORD` and `*_SECRET` variables, so the Google list stays empty.

**Tests:**
* **Unit tests:** display-name table (19 cases), client-ID parsing, the audience check (string and array `aud`, a foreign audience, switched off, malformed tokens), reading the user ID from a token. All pass.
* **Integration tests:** `nakama/integration/`, run by `deploy/scripts/integration_test.sh` against the dev stack, now also a CI job. All pass:
  * the same device gives the same user, and `created` is true only the first time;
  * a valid display name is stored, five invalid ones and a username change are refused with the expected messages;
  * Google switched off gives "not enabled" for both linking and sign-in;
  * unlinking the only device is refused and the account stays reachable;
  * server-only RPCs refuse a user session and accept the http_key;
  * the database check confirms every test account has a profile row.
* **Google enabled.** Run once with Nakama restarted and `ARENA_GOOGLE_CLIENT_IDS` set to a test ID:
  * a foreign audience is refused by our hook (code 7);
  * a forged token with the right audience passes our hook and is refused by Nakama (401, code 16, "Could not authenticate Google profile.").

**Not verified.** No real Google account or OAuth client was used. Nakama's container has no route to Google's key endpoint here, so it is not proven whether the code 16 came from the signature check or from the failed key fetch. Real Google linking stays "implemented, not verified" until a client ID exists (D4).

## 5.4 Profile RPCs — done

**Backend changes:**
* New package `nakama/internal/profile` (validation and queries) and `nakama/rpc_profile.go`. Both RPCs refuse calls without a user session.
* **`profile_get`** creates the arena row if it is missing (for accounts made before 5.3). It returns the profile with the username and display name from Nakama's account.
* **`profile_update`** takes optional `display_name`, `equipped_skin`, `equipped_trail`, `country` and `settings`:
  * the request is at most 4 KB;
  * unknown fields are refused, so a client cannot set `xp`, `account_level` or `unlocked_cosmetics`;
  * the country must be two capital letters, and `""` clears it;
  * settings must be a JSON object of at most 2 KB and 32 keys; it replaces the stored one;
  * the skin or trail must be the default or already unlocked. This is checked with the row locked (`FOR UPDATE`) inside the same transaction that writes it.
* **Display name.** It is validated with the 5.3 rules before anything is written, then saved through Nakama's `AccountUpdateId`, never by SQL on Nakama's tables. Nakama's account and our table cannot share one transaction. Validation runs before either write, so only an internal failure between the two writes could leave one changed without the other.

**Tests:**
* **Unit tests:** 24 `profile_update` payload cases (server-owned fields, trailing data, sizes, country shapes, null settings) and the cosmetics ownership rule. All pass.
* **Integration tests:** 10 tests in all with 5.3's, all passing.
  * New accounts get the expected defaults.
  * An update is returned and then read back by `profile_get`.
  * A name-only update keeps the other fields.
  * A country can be cleared.
  * Nine refused payloads give code 3 with the expected message. The profile is unchanged afterwards, including a mixed `{country, locked skin}` request.
  * Both RPCs refuse the http_key (no user) and unauthenticated calls.
  * **Session refresh:** the refresh token gives a working session token, and a garbage refresh token is refused. This is the server half of the "survives token refresh" exit criterion. The client half is 5.6.
* **One-off check:** after a profile row was deleted, `profile_get` recreated it.

## 5.5 Remote config & minimum version — done

**Backend changes:**
* **The config file.** `config/remote_config.json` is a static file (D3) copied into the image, with these fields:
  * `min_client_version` 0.5.0 and `latest_client_version`;
  * `update_url` (must be https);
  * `features` (`google_link: false`, per D4);
  * `message`.
* **Loading.** `nakama/internal/remoteconfig` reads the file. Unknown keys and bad versions are refused, and Nakama does not start with a missing or invalid file (checked once: InitModule error, exit 1).
* **`config_get`** (user session only) returns the config plus `sim_version` (4) and `server_time`.
* **Minimum version.** Device sign-in, Google sign-in and session refresh need the session variable `client_version` to be at least the minimum, otherwise they fail with code 9:
  * `client_update_required` when the version is too old;
  * `client_version is required` when it is missing or malformed.
  A `-suffix` is ignored, so 0.5.0-phase5 counts as 0.5.0. Checking at refresh means raising the minimum also stops old builds that are already signed in.

**Client changes:**
* The project now has `application/config/version="0.5.0"`.
* The Android preset is 0.5.0, code 10, so the next APK is the Phase 5 build.
* `src/online/client_version.gd` parses and compares versions with the same rules as the server.
* The online services (5.6) use it to send the version and to show the update message. Offline play never asks the server.

**Tests:**
* **Go unit tests:** version parsing, the `CheckClient` table, config rejections, and a check that the committed config loads with `google_link` off.
* **Godot unit tests** (`client_version_test`, 4/4):
  * the same table as the Go `CheckClient` test;
  * the update hint;
  * the project version equals the export preset's `version/name`.
* **Integration tests** (12/12 with the earlier ones):
  * `config_get` contents;
  * 0.4.1, garbage and missing versions refused at device sign-in;
  * 0.4.1 and a missing version refused at refresh;
  * 0.5.0 and 0.5.0-phase5 accepted.
  The earlier tests now send `client_version`.

## 5.6 Client `online/` services — done

**D2 result: the official addon is used.**
* I checked the Nakama Godot addon at commit `6dc7b39` (master after release 3.4.0) on Godot 4.7.2:
  * all 27 scripts load with no errors or warnings;
  * device sign-in with session variables, an RPC call, session refresh and the server's `client_update_required` refusal all worked against the local stack.
* It is vendored under `addons/com.heroiclabs.nakama`. Satori and the C# helpers are left out, and no file was modified. `VENDORED.md` records the source, commit, license (Apache-2.0) and the check.
* Our code reaches it only through `NakamaBackend`. The addon's own automatic refresh is off, because it would refresh without `client_version`, which the server requires.

**Client files (`src/online/`):**
* `online.gd`: the entry point, deliberately not an autoload, because the server export must be able to leave `src/online/` out. It also stores the server choice in `user://online/settings.cfg`.
* `nakama_service.gd`: the service itself. States: offline, signing in, online, update required, unavailable, disabled.
  * Device sign-in uses a random device ID kept in `user://online/device.cfg`, not a hardware ID.
  * Session and refresh tokens are stored per server URL, so servers never share a session.
  * A stored session is reused. A token that expires within 5 minutes is refreshed. If the refresh token is unusable, the service signs in again with the same device, which gives the same account.
  * A rejected session is refreshed and the call retried exactly once.
  * Only one sign-in or refresh runs at a time.
  * A 30-second timer refreshes ahead of expiry while online and retries while unavailable.
  * The version gate applies both to the server's refusal and to the remote config's `min_client_version`.
* `online_backend.gd` (interface) and `nakama_backend.gd`.
* `profile_service.gd`: fetch and update. Display names are checked locally first for instant feedback. ASCII is checked exactly; other scripts are accepted except invisible and control characters, and the server's Unicode rules are final.
* `remote_config.gd`, `server_profile.gd`:
  * dev = `127.0.0.1:7350`;
  * prod = not configured in Phase 5, so online is disabled there;
  * custom URL = debug builds only.
* `session_token.gd`.

**Backend fix found by this check.** The refresh token expired after 1 hour (Nakama's default), before the 2-hour session token. `config/nakama.yml` now sets `refresh_token_expiry_sec: 2592000` (30 days). An integration test now checks that the refresh token outlives the session token.

**Tests:**
* **Headless, fake server** (`tests/fixtures/fake_online_backend.gd`, `online_service_test`, 11/11):
  * sign-in, then the stored session reused after a restart;
  * refresh inside the margin and after hours asleep;
  * a revoked session: one refresh and one retry; a revoked refresh token: device sign-in, same account;
  * an expired refresh token is not sent;
  * update required, both from the server and from the remote config, with nothing sent afterwards;
  * unreachable, then recovered;
  * disabled without a server;
  * profile fetch and update, a local refusal and the server's refusal;
  * the display-name table shared with the Go tests;
  * URL parsing, token claims and remote-config parsing.
* **Test runner change.** `TestCase.finished` lets a test that uses `await` fail if it suspends, because the runner does not wait for coroutines.
* **Real stack** (`tools/phase5/online_check.gd`, 13/13, `results/phase5/online_check_5_6.json`):
  * sign-in and the remote config (sim version 4, `google_link` off);
  * `profile_get` and `profile_update`, plus the local and server refusals;
  * **forced refresh**;
  * **refresh after a simulated 3-hour clock jump**;
  * a corrupted token recovered;
  * an app restart reusing the session with no sign-in or refresh;
  * sign-out then sign-in returns the same account;
  * a 0.4.1 build refused (`client_update_required`);
  * an unreachable server reported as unavailable.
* **Full client suite:** 208 passed, 0 failed (4 min 54 s). Classic, the Arena modes and the goldens are unchanged.

**Notes:**
* Tokens are stored in plain text in the app's private storage (`user://`).
* Reinstalling the app creates a new device ID and so a new account until Google linking exists (D4).
* The Linux server export preset does not yet apply the documented exclusions (`src/ui/`, `src/online/`, `addons/`). That belongs to Phase 6's server work. Nothing on the server side references the online classes.

## 5.7 UI & server selection — done

**Client changes:**
* **Main menu.** A new "Online profile" button and a status line under the menu, for example "Online as Maze Fox", "Online: server unavailable" or "Update required to play online".
  * Sign-in starts in the background when the menu opens; offline modes never wait for it.
  * The waiting runs on the persistent service node (`start_then`, `run`). Menus only listen to its signals, so a menu that closes mid-sign-in leaves no coroutine behind.
* **Online profile screen** (`src/ui/online_menu.gd`):
  * when online: level, XP, account, the display name field with Save (local check first, then the server's answer), and "Link Google account (not available yet)", disabled;
  * when unavailable: the server and the reason, plus Retry;
  * when the build is too old: an update message, an Update button if the config has an `update_url`, and a note that offline modes still work.
* **Google button (D4).** It is enabled only when the server's `google_link` switch is on **and** the build has a Google client ID (`arena/online/google_client_id`). Neither exists in Phase 5.
* **Settings → Online server:** Development (`127.0.0.1:7350`), Production (not configured, so online is off) and, in debug builds only, Custom URL. Changing the server restarts the online service.
* **Android:** the APK does not allow cleartext HTTP (the Android 9+ default), so a phone needs an `https://` server. This matches D5: the dev VPS will serve the API over TLS. Settings shows this hint when an `http://` server is chosen on Android.
* **APK permission:** INTERNET is now on (it was off).

**Tests:**
* `online_menu_test` (4/4): online screen, local name refusal then a save that reaches the server, the update hint, the disabled Google button, the update-required and unavailable screens, and "flag without a client ID stays disabled". With `online_service_test`: 15/15.
* **Desktop run** against the local stack: the real main menu under Xvfb with OpenGL, driven by `tools/phase5/ui_capture.gd`.
  * The client signed in, opened the profile, saved "Maze Fox" (read back from the server) and showed the server setting.
  * Screenshots are in `results/phase5/media_5_7/`.
  * The only engine error in that run was the container's missing audio device.

**APK:** `pacman-arena-0.5.0-phase5.apk` (debug).
* version 0.5.0, code 10;
* permissions INTERNET and VIBRATE;
* `apksigner verify`: OK;
* SHA-256 `33ec075bb24acf63e57f91b3b8df1c7aef7073734ed910e459dc62bb7823a8ab`.

It has not been installed on a phone. That happens in 5.8 against the dev VPS (D5).

## 5.8 Verification — done, except the phone run (open)

**Development VPS kit (D5)**, in the backend repo:
* `deploy/docker-compose.devvps.yml` and `deploy/Caddyfile.devvps`. Caddy serves 80 and 443 with a Let's Encrypt certificate and proxies the Nakama API (HTTP and WebSocket). The plain Nakama API port is not published, the console is on 127.0.0.1 only, and PostgreSQL stays internal.
* `dev_up.sh devvps` starts it.
* `deploy/devvps.md` covers set-up, the firewall (22, 80 and 443 only), the exposure checks, the console over an SSH tunnel, and a 9-step phone checklist for APK 0.5.0.
* It was tested in the build container with `ARENA_DOMAIN=localhost`, where Caddy uses its local CA instead of Let's Encrypt:
  * from the machine's outward address only 80 and 443 answered; 7350, 7351 and 5432 were closed;
  * HTTP → HTTPS gave 308, and HSTS was set;
  * the **Go integration tests (12) passed over HTTPS** with certificate verification;
  * the **Godot client check (13/13) passed over HTTPS** with the engine's TLS, trusting the local CA through a temporary `override.cfg` (`results/phase5/online_check_5_8_https.json`).

**Final checks**, run once on the final code:

| Check | Result |
|-------|--------|
| Go `vet` (plus the integration tag) and `go test -race` (6 packages) | Pass |
| Migration test (0..2, up → down → up, schema diff, constraints) | Pass |
| API integration tests (plain HTTP in 5.6, then HTTPS through Caddy) | 12/12 |
| Godot client against the stack (HTTP in 5.6, then HTTPS) | 13/13 each |
| Full client suite | 212 passed, 0 failed (4 min 55 s) |
| APK 0.5.0 | Built and signed (5.7) |

**Exit criteria (roadmap Phase 5):**

| Criterion | Status | Evidence |
|-----------|--------|----------|
| Client signs in | Met (local stack, HTTP and HTTPS, headless and desktop UI) | `online_check`, `ui_capture`, 5.6–5.8 |
| Edits profile | Met | Same; integration tests in 5.4 |
| Survives token refresh | Met: forced refresh, refresh after a simulated 3-hour clock jump, a rejected session recovered, app restart, refresh tokens that outlive sessions | 5.4, 5.6, 5.8 |
| Go unit tests in CI | Job defined (`go`); passes locally. **Not run on GitHub**: Actions is blocked by billing | `.github/workflows/ci.yml` |
| Migration up/down test in CI | Job defined (`migrations`, plus `integration`); passes locally. **Not run on GitHub** (billing) | Same |
| Real Android connectivity (D5) | **Open**: the development server is the existing VPS 193.5.44.49 by IP over HTTP; inspection pending, nothing deployed | `deploy/devip.md` |

**Not verified:**
* Google linking with a real Google account (D4, switched off);
* the APK on a phone;
* WebSocket traffic through Caddy (no socket feature exists before Phase 6);
* the GitHub CI jobs.

**Phase 5 status: implementation complete; the phase stays open** until the phone checklist has been run against a development VPS.

## Development server by IP over HTTP (prepared, not deployed)

The user chose the existing VPS **193.5.44.49** as the development server, reached as `http://193.5.44.49` with no domain.

* **Backend** (`89cfe06`):
  * `deploy/scripts/vps_inspect.sh` is a read-only inspection: resources, ports, web servers, containers and firewall;
  * `dev_up.sh devip` publishes only the Nakama API, on port 80 (or `ARENA_HTTP_PORT`). The console stays on 127.0.0.1; gRPC and PostgreSQL are not published. Memory and CPU are limited;
  * the runbook is `deploy/devip.md`.
* **Development build:** export preset "Android Dev HTTP", built by `tools/android/build_dev_http.sh` (Gradle template, generated in `android/` and not committed).
  * Package `dev.codename.pacmanarena.proto.devhttp`, label "Pacman Arena DEV (HTTP)", version 0.5.0 (10).
  * A network security config allows cleartext only to `193.5.44.49`; the base config refuses it.
  * Feature tag `dev_http`: the default server is `http://193.5.44.49`, pre-filled as the Custom URL in Settings.
  * Output: `build/android/pacman-arena-0.5.0-dev-http.apk`. It is about 160 MB because the Gradle debug build keeps unstripped engine libraries.
* **Production build:** the "Android" preset is unchanged. It has no network security config and no cleartext flag, with target SDK 36, so Android refuses HTTP.
  * Checked with `aapt2` on `build/android/pacman-arena-0.5.0-https.apk`, re-exported from this code; the `dev_http` tag is absent.
* **Client fix:** a URL without a port now means the scheme's standard port (http 80, https 443). Before, http defaulted to 7350, so `http://193.5.44.49` would have missed the server.
* **Checks** (sandbox, not the VPS):
  * the devip stack answered only on port 80;
  * `online_check` passed 13/13 against `http://<host>` with no port (`results/phase5/online_check_devip_port80.json`);
  * client suite 213/0.

