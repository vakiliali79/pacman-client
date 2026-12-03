# 05 — Multiplayer Architecture

Status: **DRAFT — awaiting approval**  ·  Depends on AD-1 (Godot Arena Server), AD-3, AD-4

## 1. Responsibilities

| Concern | Owner |
|---------|-------|
| Identity, sessions (JWT), account linking | Nakama |
| Matchmaking queues, parties (later), private rooms | Nakama + `arena` Go module |
| Picking an Arena Server and issuing admission tickets | `arena` Go module (`fleet`, `tickets`) |
| Running the authoritative simulation | Arena Server (headless Godot, shared `core/`) |
| Persisting results, stats, ratings, leaderboards | `arena` Go module → PostgreSQL / Nakama leaderboards |
| Rendering, input, prediction | Client |

## 2. Match lifecycle

```
Client                       Nakama (+arena module)                 Arena Server
  │ AddMatchmaker(queue,props) ─▶│                                        │
  │                              │ matchmaker forms group                 │
  │                              │ MatchmakerMatched hook:                │
  │                              │  1. choose server (capacity, region,   │
  │                              │     version) & reserve slots (DB tx)   │
  │                              │  2. build MatchConfig (mode, seed,     │
  │                              │     slots, bots), sign it              │
  │                              │  3. store arena.match(status=allocated)│
  │                              │  4. per player: ticket = HMAC(...)     │
  │◀── notification "match_ready" {host, port, ticket, config_blob} ──────│
  │ ENet connect host:port ───────────────────────────────────────────────▶│
  │ HELLO{protocol, ticket, config_blob} ─────────────────────────────────▶│ verify HMAC, expiry,
  │                                                                       │ config hash; create
  │                                                                       │ match on first valid
  │◀───────────────────── WELCOME{slot, maze bytes, full snapshot} ───────│ ticket (lazy create)
  │                 … all expected players joined OR join timeout (15 s)   │
  │◀───────────────────── COUNTDOWN / START{tick0} ───────────────────────│
  │ INPUT frames (unreliable, redundant) ─────────────────────────────────▶│ 30 Hz authoritative
  │◀───────────────────── SNAPSHOT (unreliable) / EVENTS (reliable) ──────│ simulation
  │                                                                       │
  │◀───────────────────── MATCH_END{placements, stats} ───────────────────│
  │                              │◀── report_result (HTTP, HMAC, idempotent) ─│
  │                              │ tx: match, participants, stats,        │
  │                              │ ratings, leaderboards, XP              │
  │◀── notification "match_result" {rating Δ, XP} ─│                        │
```

Why lazy creation: Nakama never needs to push to the Arena Server. The signed `config_blob` carried by every ticket contains everything needed to create the match; the first valid ticket creates it and later tickets must carry the same config hash. This keeps the Arena Server free of an HTTP server and makes allocation a pure DB operation.

## 3. Arena Server fleet

* Each Arena Server **process** = one ENet host on one UDP port, hosting up to `max_matches` (default 16) matches; the main loop steps every active match at 30 Hz with a fixed-timestep scheduler (catch-up bounded to 3 ticks; overrun counters reported).
* On start and every 5 s, it calls Nakama RPC `arena_server_heartbeat` (server-to-server, `http_key` + HMAC body signature) with `{server_id, host, port, region, build_version, sim_version, capacity, active_matches, players, tick_p99_us}`.
* Allocation (Go): select servers with matching `sim_version`, `last_heartbeat < 15 s`, free capacity; order by load; `SELECT … FOR UPDATE SKIP LOCKED` on `arena.arena_server` row; increment `reserved_slots`. Stale servers are drained automatically.
* Drain mode for deploys: a server flagged `draining` gets no new matches and exits when empty.
* Scale-out: more processes per VPS (one per vCPU) or more VPS hosts; nothing else changes.

## 4. Admission tickets

```
ticket = base64url(payload) + "." + base64url(HMAC_SHA256(secret, payload))
payload = { v:1, match_id, user_id, slot, server_id, config_hash, exp (now+60 s), nonce }
```

* Shared secret between Nakama and Arena Servers (env var, rotated with key id `kid`).
* Verified in GDScript with `HMACContext` / `Crypto.hmac_digest` — no network round trip.
* Reconnection gets a **fresh** ticket (same match & slot) from RPC `arena_get_active_match`.
* A ticket for an occupied, connected slot replaces the old connection (handles half-open connections after network switch).

## 5. Transport & protocol

* Godot `ENetMultiplayerPeer` + `SceneMultiplayer.send_bytes(bytes, peer, mode, channel)`. No RPCs, no `MultiplayerSynchronizer`: the core must stay free of node paths.
* Channel 0 — reliable ordered: HELLO, WELCOME, START, EVENTS, MATCH_END, PING/PONG, KICK.
* Channel 1 — unreliable (sequenced handled by us): INPUT, SNAPSHOT.
* Encoding: `StreamPeerBuffer`, little-endian, varints; message = `[u8 type][payload]`. `PROTOCOL_VERSION` checked in HELLO.

### 5.1 Client → server: INPUT (30 Hz while direction buffer non-empty, else 10 Hz keep-alive)
```
u16 seq, u32 client_tick_estimate, u32 ack_snapshot_tick,
u8 count, count × { u32 tick, u8 dir }   # last 6 inputs (redundancy against loss)
```
The server keeps per-player input queues keyed by tick; late inputs (tick already simulated) are applied on the next tick (never rewinds authoritative state). Inputs are validated: legal direction value, rate ≤ 60 msgs/s, tick within window.

### 5.2 Server → client: SNAPSHOT (30 Hz; 15 Hz if client reports congestion)
```
u32 tick, u16 last_input_seq_processed[for this client],
u8 n_pacs  × { u8 slot, u16 tile_x, u16 tile_y, i16 offset, u8 dir|buffered_dir|flags, u8 state }
u8 n_ghosts× { u8 id, u16 tile_x, u16 tile_y, i16 offset, u8 dir, u8 mode }
u32 score[n_pacs] (only when changed, bitmask), u8 mode_phase, u16 timer
```
≈ 120–180 bytes → ≈ 5 KB/s per client downstream at 30 Hz. Pellet changes are sent as reliable `EVENTS` (pellet index list), not in snapshots. Periodic full `SimState` keyframe (every 5 s, reliable) for self-healing and rollback mode.

## 6. Client prediction & reconciliation

**Baseline (Phase 6):**
* Local pac is **predicted**: client runs `core/sim/movement.gd` on its own pac with its own inputs ahead of the server by `RTT/2 + buffer`.
* On each snapshot: rewind own pac to server state at `tick`, re-apply unacknowledged inputs; if the corrected position differs by < ½ tile, smooth over 100 ms; else snap.
* Remote pacs and ghosts are **interpolated** ~2 snapshots (≈66 ms) behind the newest snapshot.
* Pellet pickup by the local pac is shown immediately (predicted); a contested pellet given to someone else is "un-eaten" visually and the score corrected — rare and cosmetic.
* Deaths, ghost eats, rival eats, score: **server events only.**

**Upgrade (Phase 7, optional):** full-state rollback prediction. Because the core is deterministic and cloneable, the client can keep the last authoritative `SimState`, simulate forward to "now" using known inputs and *predicted* remote inputs (assume rivals keep their current intent), and render that. Ghost motion then becomes accurate locally, which removes the "ghost hit me while it was visually 2 tiles away" problem. Cost: ≤ 10 re-simulated ticks per snapshot, cheap for a grid sim; measured before enabling.

**Fairness rule:** collisions are decided on the server's state at the server tick. No lag compensation rewinds (too exploitable with ghosts that are server-controlled); turn buffering + cornering window provide the forgiveness instead.

## 7. Clock sync

PING/PONG every 2 s on channel 0 → RTT EWMA and jitter; client estimates `server_tick_now` and runs its prediction clock slightly ahead, adjusting speed ±2 % to converge (never jumping).

## 8. Reconnection

| Situation | Behaviour |
|-----------|-----------|
| Packet loss / brief stall | No action; inputs redundant; snapshots self-heal. |
| ENet disconnect | Server marks slot `disconnected`, starts grace timer (default 45 s casual, 60 s ranked). |
| Absent avatar policy | Casual: **bot takeover** (same bot code) after 3 s. Ranked: avatar continues its last intent and stops at the next junction; still vulnerable (no stalling exploits). Configurable per mode. |
| Client comes back (same app run or after restart) | Client keeps `{match_id, expires}` in `user://active_match.json`. On launch/resume/network-change it calls `arena_get_active_match` → fresh ticket → HELLO(reconnect) → WELCOME with maze + full keyframe + events since → resumes. |
| Grace expires | Slot permanently bot-controlled (casual) or forfeited (ranked: placement frozen at leave time, counted as loss). |
| Arena Server crash | Heartbeat stops; Nakama marks matches `aborted` after 20 s, notifies players, no rating change. |
| Nakama down mid-match | Match continues; Arena Server spools results to disk and retries with backoff (idempotent by `match_id`). |
| Android backgrounding | No special network message (OS may kill the app); handled by the rows above. |

## 9. Matchmaking

* Queues: `casual_ffa`, `ranked_ffa`, later `team_2v2`… Properties: `region`, `client_version`, `sim_version`, `rating_ordinal` (ranked), `party_size`.
* Query widens over time (rating window ±150 → ±400 → any after 60 s); min/max count per queue (FFA: 2–8, target 6).
* Casual: after 20 s with ≥ 1 human, fill to target with bots of matching difficulty.
* Private rooms: RPC `arena_create_room` → code; host starts → same allocation path.
* Version gating: matchmaker property `sim_version` must be equal.

## 10. Security & anti-cheat

* Clients send only direction intents; the server ignores anything else.
* Tickets are short-lived, single-match, slot-bound, signed.
* Results only from Arena Servers via authenticated server-to-server RPC; Nakama leaderboards are `authoritative=true`.
* Rate limiting in Nakama hooks (RPC per user per minute) and in Arena Server (input msgs, connection attempts per IP).
* Server-side anomaly flags (impossible input rates, repeated disconnects to dodge losses) → `arena.audit_event`.
* Offline score verification via replay re-simulation (`replay_verifier.gd`) — see backend `04-database-schema.md` (`single_player_run`).
* Secrets never ship in the APK (the client only knows the Nakama server key, which is public by design).

## 11. Bandwidth & performance budgets

| Item | Budget |
|------|--------|
| Downstream per client | ≤ 8 KB/s |
| Upstream per client | ≤ 2 KB/s |
| Server tick (8 pacs + 8 ghosts + bots) | p99 ≤ 1.5 ms on VPS vCPU |
| Matches per process | 16 (configurable), 1 process per vCPU |
| Join → start | ≤ 3 s after all players connect |
