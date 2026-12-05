# 05 — Multiplayer Architecture

Status: **Revised after architecture review (changes A, B)**. Numbers in this document are **measured in Phase 0** (see `phase0-report.md` and `results/phase0/*.json`) unless marked *target*.

## 1. Responsibilities

| Concern | Owner |
|---------|-------|
| Identity, sessions (JWT), account linking | Nakama |
| Matchmaking queues, private rooms | Nakama matchmaker + `arena` Go module hook |
| Fleet registry, health, allocation, tickets, crash recovery | `arena` Go module (`internal/fleet`, `internal/tickets`) |
| **Starting / restarting** Arena Server processes | The host's process supervisor (systemd template unit or Compose `restart: always`) — **not Nakama** |
| Authoritative simulation | Arena Server (headless Godot, shared `core/`) |
| Results, stats, ratings, leaderboards | `arena` Go module → PostgreSQL / Nakama leaderboards (Phase 6+) |
| Rendering, input, prediction | Client |

## 2. Server orchestration (change A)

Nakama has no built-in way to start or manage external Godot processes, and this design does not assume one. Orchestration has five parts.

### 2.1 Starting Arena Server processes
* Each Arena Server is an OS process: `arena-server --headless -- --transport=enet --port=<P> --server-id=<host>-<P> --register …`.
* Processes are started and restarted by **systemd** (`pacman-backend/deploy/systemd/arena-server@.service`, one instance per UDP port, `Restart=always`) or by Docker Compose replicas with `restart: unless-stopped`. Scaling = enabling more instances / ports, or more hosts.
* A process hosts **many matches** (one ENet host, one port). Measured capacity in §7 decides how many processes per vCPU.
* No process talks to Nakama until it is ready; a process that crashes is restarted by the supervisor within ~2 s and re-registers itself.

### 2.2 Registration and health (heartbeat)
* Every 5 s each process calls `arena_server_heartbeat` (server-to-server RPC, `POST /v2/rpc/arena_server_heartbeat?http_key=…&unwrap`, private network only) with `{server_id, host, port, region, build, sim_version, capacity_slots, players, matches[], tick_p99_us, draining}` (`src/server/nakama_backchannel.gd`, non-blocking).
* The Go fleet registry marks a server **dead after 15 s** (3 missed heartbeats). RPCs called with a user session are rejected (`serverOnly`).
* Heartbeats also confirm which allocated matches actually started on the process.

### 2.3 Assigning matches (allocation)
On `MatchmakerMatched` the Go hook:
1. Generates `match_id` and `seed`, builds the binary `MatchConfig` (byte-identical to GDScript `MatchConfig.to_bytes()`, verified by tests on both sides).
2. `Registry.Allocate(match_id, players, sim_version, region)`: filters servers that are `active`, fresh, same `sim_version` (and region), with enough free slots (`capacity − players − reserved`), and picks the **least-loaded** one; reserves the slots.
3. Signs one ticket per player and sends a `match_ready` notification (code 100) `{match_id, host, port, slot, ticket}`.
4. Returns `""` — Nakama hosts no match; gameplay happens on the Arena Server.
If no server has capacity, players get `match_aborted {reason: no_capacity}` (code 101) and can re-queue.

Phase 0 keeps the registry in memory (single Nakama node). Phase 6 moves it onto `arena.arena_server` rows with `SELECT … FOR UPDATE SKIP LOCKED` so several Nakama nodes can allocate safely; the algorithm stays the same.

### 2.4 Secure connection tickets
```
ticket  = base64(payload_json) + "." + base64(HMAC-SHA256(ARENA_TICKET_SECRET, payload_json))
payload = {v, kid, match_id, user_id, slot, server_id, cfg: base64(MatchConfig), exp (now+60 s), nonce}
```
* Verified locally by the Arena Server (`MatchTicket.verify`): MAC (constant-time compare), expiry, `server_id` must be this process, slot in range, `sim_version` matches. Nothing else is trusted from the client.
* **Lazy match creation:** the first valid ticket for an unknown `match_id` creates the match from the signed config; later tickets must carry the identical config. Nakama never has to push to the Arena Server, so the Arena Server exposes no HTTP endpoint.
* A newer ticket for an occupied slot replaces the old connection (half-open connections after a network switch).
* `kid` allows secret rotation (two secrets accepted during rotation).

### 2.5 Routing players to the right server
The ticket notification carries `host:port`. On reconnect (app restart, network change) the client calls `arena_get_active_match`, which uses `Registry.Locate(match_id)` and returns the current `host:port` and a **fresh** ticket, or `{active:false}` if the match ended or was aborted.

### 2.6 Cleaning up matches
| Case | Action |
|------|--------|
| Match ended normally | Arena Server sends results (Phase 6), removes the match 3 s after `MATCH_END`, and calls `arena_match_ended` → registry releases the allocation and forgets the user→match mapping. |
| Nobody joined within 15 s | Arena Server marks the match `ABORTED` and removes it; the Go registry expires the unconfirmed reservation after 30 s (`never_started`) and notifies players. |
| All humans gone longer than the grace window (45 s) | Arena Server aborts the abandoned match (bots do not play on alone). |
| Draining (deploy) | `--drain-after-s` / SIGTERM (Phase 6): the server refuses new matches (`REJECT draining`), reports `draining` in its heartbeat (so it gets no allocations), and exits when its last match ends. |

### 2.7 Recovering from server crashes
* The process supervisor restarts the process; on restart it registers as a fresh, empty server.
* The Go sweeper (every 2 s) marks the silent server dead after 15 s, aborts all matches allocated to it, and sends `match_aborted {reason: server_dead}` to their players. No results and no rating change. Clients return to the menu, and `arena_get_active_match` reports `active:false`.
* Matches are **not** migrated to another server in v1: state lives only in the crashed process. Possible later: periodic `SimState` snapshots to Nakama so another server can resume a match.
* Nakama crash or restart: running matches continue on the Arena Servers, and heartbeats and results are retried. Phase 6: results are spooled to disk until Nakama is back.

**Measured in Phase 0** (`tools/e2e/orchestration_e2e.py`, local, 2 Arena Servers, 8 users): both servers self-registered; matchmaking → allocation → `match_ready` with tickets; all 8 clients connected and played on the allocated server; the reconnect lookup returned a fresh ticket. After `SIGKILL` of that server, every player received `match_aborted/server_dead` **12.9 s** after the kill; the fleet showed the server `dead` and the other `active`; the lookup returned `active:false`.

## 3. Match lifecycle

```
Client                       Nakama (+arena module)                  Arena Server (supervised process)
  │                              │◀──────── heartbeat every 5 s ─────────│ (self-registration)
  │ matchmaker_add ─────────────▶│                                        │
  │                              │ MatchmakerMatched → Allocate → sign    │
  │◀─ notification 100 {host, port, slot, ticket} ─│                       │
  │ ENet connect + HELLO{ticket} ─────────────────────────────────────────▶│ verify, lazy-create
  │◀──────────────────── WELCOME{slot, level, full state} ─────────────────│
  │ INPUT (unreliable, redundant) ────────────────────────────────────────▶│ 30 Hz simulation
  │◀──────────────────── SNAPSHOT (unreliable) / EVENTS (reliable) ────────│
  │◀──────────────────── MATCH_END ────────────────────────────────────────│
  │                              │◀── arena_match_ended / results (P6) ───│
```

## 4. Network transport comparison (change B)

**Method.** A prototype of each option carries the same binary gameplay protocol behind one interface (`NetTransport`):
1. **Nakama realtime socket**: relayed match over WebSocket with Nakama's JSON envelope and base64 payload. The Arena Server joins as a user; clients send only to its presence and accept data only from it.
2. **Godot ENet**: low-level `ENetConnection`; channel 0 reliable, channel 1 unreliable.
3. **Custom UDP binary protocol**: `PacketPeerUDP` plus our own reliability layer (sequence numbers, cumulative acks, retransmit, timeouts).

Each run: 1 Arena Server, 8 clients in one match, 60 s, scripted inputs with random tick phase. Client 0 vanishes silently at 24 s (no goodbye packet; for Nakama the socket stays open but goes silent) and reconnects 5 s later. Network profiles come from a user-space impairment proxy (`tools/nettest/impair_proxy.py`), because kernel netem is unavailable in the build container:

| Profile | One-way delay | Jitter | Loss | TCP model |
|---|---|---|---|---|
| lan | 0 | 0 | 0 | — |
| good_4g | 30 ms | ±5 ms | 0 | — |
| mobile | 50 ms | ±15 ms | 1 % | each lost segment = ≥ 200 ms retransmit stall that also blocks later bytes |
| poor | 80 ms | ±25 ms | 3 % | same |

**Results** (8 clients, 60 s each; full data in `results/phase0/transport_comparison.json`):

| Transport / profile | input→ack p50 / p99 (ms) | RTT p50 / p99 | snapshot loss* | snapshot gap p99 / max (ms) | down / up per client (B/s, on the wire†) | rejoin‡ | silent-drop detection |
|---|---|---|---|---|---|---|---|
| ENet / lan | 14 / 35 | 7 / 14 | 0.01 % | 35 / 69 | 3 244 / 414 | 23 ms | 5.6 s |
| ENet / good_4g | 90 / 104 | 69 / 83 | 0.11 % | 42 / 111 | 3 205 / 486 | 651 ms | 5.7 s |
| ENet / mobile | 124 / 166 | 110 / 138 | 1.17 % | 62 / 110 | 3 167 / 531 | 736 ms | 6.6 s |
| ENet / poor | 186 / 255 | 172 / 214 | 8.19 % | 83 / 145 | 3 096 / 596 | 368 ms | 8.0 s |
| UDP / lan | 14 / 35 | 7 / 14 | 0.00 % | 41 / 48 | 2 946 / 270 | 23 ms | 5.0 s |
| UDP / good_4g | 90 / 104 | 69 / 82 | 0.07 % | 42 / 152 | 2 939 / 324 | 141 ms | 5.0 s |
| UDP / mobile | 124 / 166 | 110 / 138 | 1.09 % | 62 / 124 | 2 907 / 358 | 230 ms | 5.0 s |
| UDP / poor | 186 / 283 | 166 / 214 | 7.79 % | 83 / 152 | 2 884 / 427 | 327 ms | 5.0 s |
| Nakama WS / lan | 21 / 35 | 7 / 14 | 0 % | 36 / 65 | 11 474 / 3 326 | 24 ms | 25.0 s |
| Nakama WS / good_4g | 76 / 104 | 69 / 83 | 0 % | 42 / 170 | 11 412 / 3 976 | 215 ms | 24.4 s |
| Nakama WS / mobile | 124 / **331** | 111 / **317** | 0 % | **214** / 287 | 11 382 / 4 541 | 359 ms | 24.6 s |
| Nakama WS / poor | 200 / **552** | 186 / **532** | 0 % | **283** / **843** | 11 386 / 5 458 | 763 ms | 24.4 s |
| ENet + DTLS / mobile | 124 / 172 | 110 / 132 | 1.28 % | 62 / 97 | 3 130 / 527 | 1 224 ms | — |

\* Snapshots that never arrived **or arrived after a newer one** (stale snapshots are discarded). With ±25 ms jitter on a 33 ms send interval, about 6 % of snapshots are reordered, which is why "poor" shows ~8 % on both UDP transports at 3 % raw loss. Over TCP nothing is lost, but it arrives late.
† ENet: ENet protocol bytes (headers and acks; excludes 28 B IP/UDP per packet). UDP: datagram payload including our header. Nakama: WebSocket frame payloads (JSON); excludes TCP/IP and TLS overhead, so the real gap is larger.
‡ From reconnect attempt to WELCOME with full state: transport handshake + HELLO + WELCOME round trips through the impaired link.

Server-side cost per 8-player match (same runs): Arena Server ≈ 2.3–2.7 % of one core for ENet/UDP and 3.2–3.5 % for Nakama. **Plus Nakama itself spends 4.6–5.8 % of a core relaying that one match.**

**Evaluation**

| Criterion | Nakama realtime socket | Godot ENet | Custom UDP |
|---|---|---|---|
| Latency (normal) | Same as UDP on clean links | Best (equal to custom UDP) | Best |
| Latency under loss | **Poor**: TCP head-of-line blocking; p99 2× and snapshot gaps up to 0.85 s on "poor" | Good | Good |
| Reliability | Everything reliable (TCP), so stale data is delayed rather than dropped | Reliable + unreliable channels, fragmentation, congestion control built in | Only what we build. The prototype has no fragmentation, no congestion control, and no MTU handling (WELCOME must fit one datagram) |
| Security | TLS (wss) via the reverse proxy; Nakama session auth | Plain by default; **DTLS available built in** (measured above: no latency cost; slower handshake) | Plain; DTLS would have to be integrated by us (`PacketPeerDTLS`) |
| Implementation complexity | Low for us, but relay semantics are not authoritative: any match member can send to any other, so clients must filter by the authority's session | Low: engine built-in, no extra dependency | **High**: reliability, ordering, fragmentation, congestion and encryption are all ours to build and maintain |
| Bandwidth | **3.5× down, 8–10× up** (JSON + base64) before TCP/TLS; protobuf would shrink it but not remove the relay hop | ~3.2 KB/s down, ~0.5 KB/s up | ~2.9 KB/s down, ~0.35 KB/s up (≈ 10 % less than ENet) |
| Reconnection | Socket must be re-established; silent drops detected only after ~25 s (Nakama ping/pong defaults) | Fast; silent drop detected in 5.6–8 s (timeouts configurable) | Fast; detection at our 5 s timeout |
| Server cost | Extra hop: Nakama CPU ≈ 2× the Arena Server's own cost | Lowest | Lowest |
| UDP-blocked networks | Works (TCP 443) | Fails | Fails |

**Recommendation (for approval with this report):** **Godot ENet** (low-level `ENetConnection`, no `SceneMultiplayer` RPCs) as the gameplay transport, with **DTLS enabled in production**.
* It matches custom UDP on latency, at ~10 % more bandwidth, with no reliability, fragmentation or encryption code of our own to maintain.
* Nakama's realtime socket stays for meta-game traffic only: matchmaking, notifications, presence.
* The `NetTransport` abstraction keeps a **WebSocket fallback** for UDP-blocked networks possible (direct WSS to the Arena Server, not via Nakama's relay). It is not built in v1.
* The custom-UDP prototype stays in the repo as a test reference only.

## 5. Wire protocol (transport-independent)

`NetMsg` (`src/net/protocol/messages.gd`), little-endian, `[u8 type][payload]`:

| Message | Dir | Channel | Content |
|---|---|---|---|
| HELLO | C→S | reliable | u16 protocol version, ticket |
| WELCOME | S→C | reliable | slot, tick, MatchConfig, compressed level (tiles + items), compressed full `SimState` |
| INPUT | C→S | unreliable | newest seq + last ≤ 6 `(seq, dir)` (redundancy against loss) |
| SNAPSHOT | S→C | unreliable | tick, ack seq (per client), pacs (tile x/y, progress, dir/intent/flags, score), ghosts. **101 bytes for 8 pacs + 4 ghosts** |
| EVENTS | S→C | reliable | tick + list of sim events |
| PING / PONG | both | unreliable | client ms |
| MATCH_END | S→C | reliable | reason, scores |
| REJECT | S→C | reliable | reason (protocol, ticket, config, ended, draining) |

The server ignores any client message type outside {HELLO, INPUT, PING}. Inputs are validated (direction range, monotonic seq).

## 6. Client prediction, clock sync, reconnection policy

The design is unchanged from the proposal; implementation starts in Phase 6–7.
* Prediction: the local pac is predicted with the shared core, remote actors are interpolated about 66 ms behind, the server reconciles; optional full-state rollback later.
* Clock sync: PING/PONG with an EWMA.
* Reconnection policy: grace window 45 s (casual) and 60 s (ranked). Casual: bot takeover after 3 s (implemented in `ServerMatch`). Ranked: the avatar continues to the next junction and stops. The client keeps `{match_id}` locally and calls `arena_get_active_match` on resume.
* Measured detection times (§4) set the ENet timeout. Phase 7 tunes it to ~4 s.

## 7. Performance and scalability (change E)

Only measured values are stated here. The measurement method and raw data are in `phase0-report.md` §5 and `results/phase0/server_load.json`.

## 8. Security & anti-cheat

Unchanged from the proposal, plus:
* Ticket MAC is verified in constant time, bound to server, slot and config, and expires after 60 s.
* Server-only RPCs reject calls that carry a user session.
* DTLS planned for gameplay traffic.
* Replay verification limits are documented in `09-testing-strategy.md` §2a.
