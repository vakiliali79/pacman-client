# 08 — Development Roadmap

Status: **Phase 0 complete (`phase0-report.md`); Phase 1 complete and approved (real-device run passed on a Xiaomi 2312DRA50G, `phase1-report.md`); Phase 2 complete (60 FPS on the Xiaomi, stabilisation pass in build 0.2.2, `phase2-report.md`). Phase 3 re-scoped to Arena `large_timed` (approved direction 2026-12-03); design in `phase3-design.md` **approved** (revision 3, commit `afbc343`); subphase 3.0 (baseline freeze) done; subphase 3.1 (timed mode, SIM_VERSION 3) done; subphase 3.2 (Large Arena map `arena:large_v1`) done, map review approved; subphase 3.3 (Large Arena AI roaming) done and accepted; subphase 3.4 (match session, timer, leaderboard) done; subphase 3.4b (camera follow, minimap) done; subphase 3.5 (Large Arena setup and results UI) done; subphase 3.6 (server and backend sync, no deploy) done; subphase 3.7 (verification, device run) done: **Phase 3 complete**, final build 0.3.0-phase3 (`phase3-report.md` §3.7; the device run was a manual play-test reported as passed, with no on-device measurements). Phase 4 (advanced enemy and player AI, `phase4-plan.md`) **complete**, final build 0.4.1 (`phase4-report.md`). The device run was a manual play-test of 0.4.1, reported by the user as running fine; FPS, frame pacing, memory and temperature were not independently reviewed. Phase 5 (backend foundation) **complete**: plan `phase5-plan.md`, milestones 5.1–5.8 (`phase5-report.md`), build 0.5.0; the user reported the real-Android test against the development server (193.5.44.49, `pacman-backend/deploy/devip.md`, client `087c285`) as passed; GitHub CI jobs defined but not run (billing). **Graphics & visual identity** (the user's "Phase 6"; the art part of Phase 9 below, brought forward, which its ∥ 6–8 allows) on branch `phase6-visual-identity`: `phase6-plan.md`, `phase6-report.md`; the user reported the phone check as passed. **Accounts, progression & social** (the user's "Phase 7"; the progression part of Phase 8 below — stats, XP and levels, replay upload and server verification, achievements — plus friends on Nakama, and account transfer and deletion) on branch `phase7-accounts-progression-social`: `phase7-plan.md`, `phase7-report.md`, build 0.7.0; nothing deployed; the real-phone check is pending. Leaderboards, ratings, seasons, ranked and the Daily Challenge of Phase 8 are not done. The numbering of the phases below is not changed; the user's eight-phase roadmap is the plan of record. Phase 3b (procedural levels) remains deferred.**

Each phase has a single goal, a deliverable you can run, and exit criteria. Phases are ordered so that **offline gameplay is fun before any online work**, and online work does not block offline polish. Phases marked ∥ can run in parallel with the previous one.

| Phase | Name | Depends on | Size* |
|-------|------|------------|-------|
| 0 | Foundations & risk spikes | — | S |
| 1 | Deterministic core simulation | 0 | M |
| 2 | Playable offline prototype (render + touch) | 1 | M |
| 3 | Arena `large_timed` (180 s, large map, score ranking): see `phase3-design.md` | 2 | M |
| 3b | Procedural levels & difficulty curve (was Phase 3) | 1 (∥ 2) | M |
| 4 | AI: ghosts tiers, pac bots, offline modes | 1, 3 | M |
| 5 | Backend foundation (Nakama, DB, auth, profiles) | 0 (∥ 1–4) | M |
| 6 | Arena Server & online FFA | 4, 5 | L |
| 7 | Reconnection, resilience, rollback prediction | 6 | M |
| 8 | Stats, ratings, leaderboards, verified replays, Daily Challenge | 5, 6 | M |
| 9 | Content & polish (art, audio, UX, modes, accessibility, perf) | 4 (∥ 6–8) | L |
| 10 | Production deployment, ops, beta & release | 7, 8, 9 | M |

\*S ≈ 1–2 weeks, M ≈ 2–4 weeks, L ≈ 4–8 weeks for one developer; indicative only.

---

### Phase 0 — Foundations & risk spikes ✅ (done 2026-12-03)
* Godot project skeleton, pinned engine version, export presets (Android debug, Linux dedicated server), CI running headless tests, Android debug APK built in CI.
* **Spike A (RISK-2):** integer movement + PRNG (implemented as xoshiro128**); same replay hashed on x86-64 and ARM64 → identical.
* **Spike B (RISK-1/4):** headless Godot server stepping 32 dummy matches at 30 Hz; measure CPU and RAM.
* **Spike C (RISK-3):** two phones over ENet via a VPS with link conditioner; feel test of turn buffering + prediction.
* Backend repo skeleton: docker-compose with Postgres + Nakama + hello-world Go RPC.
* Also done (review changes A–E): orchestration prototype with Nakama + Go plugin; transport comparison (Nakama socket / ENet / custom UDP, + DTLS); revised maze validation; cross-platform determinism suite; measured server resources.
* **Exit:** spikes documented with numbers; AD-1…AD-9 confirmed or revised. → `phase0-report.md`.

### Phase 1 — Deterministic core simulation ✅ (done 2026-12-03; real-phone run passed, user-reported)
* `core/`: grid, actors, movement with cornering/turn buffer, pellets, power orbs, collisions (incl. crossing), scoring, lives, Classic mode rules, events, snapshot/restore, state hash, replay record/playback.
* Hand-authored test mazes (original).
* Exact task list: `phase0-report.md` §9. Delivered: sim v2 rules, replay v1 + verifier, invariant fuzzer (10 000 seeds), Android debug APK with on-device test screen, cross-architecture runs (x86_64, ARM64, 32-bit ARM). Results: `phase1-report.md`.
* **Exit:** every rule has a test (GDScript has no line-coverage tool, so this replaces the coverage target); golden hashes identical on x86_64, ARM64 **and a real Android device**; invariant fuzzer clean for 10 000 seeds; replay round-trip + tamper tests; on-device sim benchmark within budget.

### Phase 2 — Playable offline prototype ✅ (implemented 2026-12-03; 60 FPS run on the phone pending)
* Done: `game/GameSession` (fixed step, pause, restart, level transitions, replay saving), two original Classic mazes, Easy/Normal/Hard presets, 0–3 AI rivals in Classic and 1–7 AI opponents in Arena, maze renderer (render-to-texture), pellet MultiMesh, interpolated actors, effects, synthesized sound, menus, HUD, FPS overlay, on-device performance test.
* Planned: `session/LocalSession`, maze renderer, pellet MultiMesh, actor views with interpolation, HUD, swipe + D-pad, pause, basic menus, simple ghost AI (tier 0).
* **Exit:** Classic playable on an Android device at 60 FPS with hand-made mazes; input-to-intent ≤ 1 frame; internal playtest sign-off on controls feel.

### Phase 3 — Arena `large_timed` (design approved: `phase3-design.md` rev. 3, `afbc343`; 3.0 baseline freeze done)
* New mode id 2 (Large Arena): exactly 180 s, no early end on an empty maze, ranking by score then items collected (exact ties share a rank), dedicated 29 × 37 map for up to 8 players, drawn at Classic's tile scale and never shrunk to fit (27 × 33 fallback if readability fails); smooth camera follow clamped to the map, and an informational minimap, wherever the map exceeds the screen (Large Arena only, presentation-side, no effect on the simulation); timer + live leaderboard + results UI. Item respawn designed as a future extension, off and not implemented. `SIM_VERSION` 3, with the `SIM_VERSION` 2 golden hashes and replays still valid. Classic and the Small Arena keep their Phase 2.2 behaviour exactly (fixed camera, no minimap).
* **Exit:** acceptance criteria of `phase3-design.md` §5 met, including the device run.
* **Status: complete** (build 0.3.0-phase3). Automated host checks pass. The device run was a manual play-test on the user's phone, reported as passed; the device model, frame rate, temperature, memory and the scripted adb tests were not measured or run.

### Phase 3b — Procedural levels & difficulty (was Phase 3; moved after the Arena re-scope)
* Full generator pipeline, validators, retries, fallback library, difficulty curve, variants (at least DARK), maze viewer tool, seed-sweep CI job.
* **Exit:** 50 000-seed sweep per band passes; p99 generation ≤ 30 ms on target phone; golden checksums in place; Classic Endless runs indefinitely.

### Phase 4 — AI & offline modes
* Ghost personalities, tiers 1–2, coordinator, multiplayer target selection; pac bots with profiles; Arena FFA mode; Skirmish (1 + 1–7 bots).
* Play-through statistical CI for generator bands.
* **Exit:** tournament harness shows profile ordering; Skirmish with 7 bots holds 60 FPS and ≤ 1 ms tick on target phone.
* **Status: complete** (build 0.4.1, `phase4-report.md`). Profile ordering is shown by the tournament harness under the criteria accepted at the 4.7b review: Expert beats Normal 81% in duels; the duel and Large ladder rankings are ordered; Small Arena puts Easy lowest and Expert highest, with Normal and Hard tied within 75 Elo; Hard ghosts are at least 15% more lethal at equal speeds. The device run was a manual play-test reported as passed. The 60 FPS and ≤ 1 ms tick criteria were **not independently measured** on the phone (no Performance Test report was reviewed). Procedural-level statistical CI is still deferred with Phase 3b (P7).

### Phase 5 — Backend foundation ∥
* Nakama + PostgreSQL via compose; Go module; `arena` schema migrations; device auth + Google linking; profile RPCs; remote config & min version; client `online/` services; settings for server selection (dev/prod).
* **Exit:** client signs in, edits profile, survives token refresh; Go unit tests + migration up/down test in CI.

### Phase 6 — Arena Server & online FFA
* `server/` entry point, match host, ticket verification, protocol codec, snapshots/events, prediction & interpolation, fleet heartbeat & allocation, matchmaker hook, casual queue with bot backfill, result reporting & idempotent ingestion, match history.
* **Exit:** 8 real clients on real mobile networks complete matches with acceptable feel; load test on the target VPS type with a **separate load-generator machine** determines matches/process and processes/vCPU; DB-backed fleet registry; DTLS on; no client-submitted result path exists.

### Phase 7 — Reconnection & resilience
* Grace window, absent-avatar policies, active-match lookup, rejoin with keyframe, server crash → abort path, result spooling; optional full rollback prediction behind a flag.
* **Exit:** automated chaos tests (kill client, switch network, kill Nakama, kill Arena Server) all end in the documented state.

### Phase 8 — Progression & competitive
* Stats aggregation, XP/levels, OpenSkill ratings, seasons, ranked queue, authoritative leaderboards, replay upload + server verification, Daily Challenge, achievements.
* **Exit:** tampered replays rejected in tests; leaderboard writes only from server paths (verified by test with client credentials).

### Phase 9 — Content & polish ∥
* Original art & audio, themes, juice, tutorial, Team Arena and Last Pac Standing, private rooms, accessibility options, localisation pipeline, performance pass on low-end devices, battery mode.
* **Exit:** device matrix (low/mid/high) meets budgets; public title & IP review done (RISK-8).

### Phase 10 — Production & release
* Production VPS hardening, TLS, backups + restore drill, monitoring/alerts, deploy scripts, Play Console (internal → closed → open testing), privacy policy, crash reporting.
* **Exit:** closed beta with real players for 2 weeks without data loss or P1 incidents → production release.

## Post-launch candidates
WebSocket fallback transport, parties & friends, Ghost Rush mode, regional servers, spectate/replay viewer, cosmetics store.
