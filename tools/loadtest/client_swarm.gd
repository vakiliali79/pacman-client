extends SceneTree
## Load-test / transport-comparison client swarm (one process, many clients).
##   godot --headless --path . -s tools/loadtest/client_swarm.gd -- \
##     --transport=enet|udp|nakama --host=127.0.0.1 --port=7777 --matches=1 \
##     --players=8 --duration=60 --secret=dev-secret --server-id=local-1 \
##     [--nakama-info-file=f] [--reconnect=1] [--out=result.json] [--label=x]
## Tickets are signed locally with the shared secret (Nakama's role in Phase 0).

class Client:
	var id: int
	var match_id: String
	var slot: int
	var t: NetTransport
	var state := "connecting"
	var rng: DetRng
	var seq := 0
	var history: Array = []
	var sent_at: Dictionary = {}     # seq -> usec
	var acked := 0
	var last_snap_tick := -1
	var last_snap_usec := 0
	var next_change_tick := 0
	var local_tick := 0
	var hello_usec := 0
	var welcome_usec := 0
	var reconnect_phase := 0         # 0 none, 1 dropped, 2 reconnecting, 3 done
	var reconnect_start_usec := 0
	var ticket := ""
	var tick_accum := 0              # random phase vs the server tick


var args := {}
var clients: Array[Client] = []
var lat_ms := PackedFloat32Array()
var rtt_ms := PackedFloat32Array()
var gap_ms := PackedFloat32Array()
var join_ms := PackedFloat32Array()
var snaps := 0
var snaps_missing := 0
var events_msgs := 0
var match_ends := 0
var rejects := 0
var reconnect_results: Array = []
var start_usec := 0
var duration_usec := 0
var tick_accum := 0
var last_usec := 0
var transport_kind := "enet"
var finished := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	Engine.max_fps = int(args.get("max-fps", "240"))
	transport_kind = args.get("transport", "enet")
	var n_matches := int(args.get("matches", "1"))
	var players := int(args.get("players", "8"))
	duration_usec = int(args.get("duration", "30")) * 1000000
	var secret: PackedByteArray = args.get("secret", "dev-secret").to_utf8_buffer()
	var nk_mid := ""
	var nk_sess := ""
	var nk_tokens: Array = []
	if transport_kind == "nakama":
		var info := FileAccess.get_file_as_string(args.get("nakama-info-file", "")).strip_edges().split(" ")
		nk_mid = info[0]
		nk_sess = info[1]
	var id := 0
	for m in n_matches:
		var cfg := MatchConfig.new()
		cfg.mode = MatchConfig.MODE_ARENA_FFA
		cfg.seed = 1000 + m
		cfg.player_count = players
		cfg.ghost_count = 4
		# unique per swarm process: several swarms may start in the same second
		var mid := "%s-%d-%d-%d" % [args.get("label", "load"), OS.get_process_id(), Time.get_ticks_usec(), m]
		for s in players:
			var c := Client.new()
			c.id = id
			id += 1
			c.match_id = mid
			c.slot = s
			c.rng = DetRng.new(c.id * 7919 + 1)
			c.ticket = MatchTicket.sign({"v": 1, "kid": 1, "match_id": mid, "user_id": "u%d" % c.id, "slot": s,
				"server_id": args.get("server-id", "local-1"), "cfg": Marshalls.raw_to_base64(cfg.to_bytes()),
				"exp": int(Time.get_unix_time_from_system()) + 600, "nonce": c.id}, secret)
			c.tick_accum = c.rng.range_n(33333)
			c.t = _make_transport(c, nk_mid, nk_sess)
			if c.t == null:
				push_error("client %d failed to connect" % c.id)
				quit(2)
				return
			clients.append(c)
	start_usec = Time.get_ticks_usec()
	last_usec = start_usec
	print("SWARM_STARTED clients=%d" % clients.size())


func _make_transport(c: Client, nk_mid: String, nk_sess: String) -> NetTransport:
	var host: String = args.get("host", "127.0.0.1")
	var port := int(args.get("port", "7777"))
	match transport_kind:
		"enet":
			var e := EnetTransport.new()
			if args.has("dtls"):
				var cert := X509Certificate.new()
				cert.load(args["dtls"])   # server's self-signed cert = trusted CA (pinning)
				return e if e.connect_to(host, port, "arena.local", TLSOptions.client(cert)) == OK else null
			return e if e.connect_to(host, port) == OK else null
		"udp":
			var u := UdpTransport.new()
			return u if u.connect_to(host, port) == OK else null
		"nakama":
			var n := NakamaSocketTransport.new()
			var tok := NakamaSocketTransport.authenticate(args.get("nakama-host", "127.0.0.1"), int(args.get("nakama-port", "7350")), "defaultkey", "loadtest-device-%06d-%d" % [c.id, Time.get_ticks_msec()])
			if tok == "" or n.open(host, port, tok) != OK or not n.wait_open():
				return null
			return n if n.join_match(nk_mid, nk_sess) else null
	return null


func _process(_d: float) -> bool:
	if finished:
		return true
	var now := Time.get_ticks_usec()
	var dt := now - last_usec
	last_usec = now
	for c in clients:
		c.tick_accum += dt
		var do_tick := false
		if c.tick_accum >= 33333:
			c.tick_accum -= 33333
			do_tick = true
		_reconnect_driver(c, now)
		if c.t == null:
			continue
		for ev: Array in c.t.poll():
			match ev[0]:
				NetTransport.EV_CONNECT:
					if c.state == "connecting":
						c.state = "hello"
						c.hello_usec = Time.get_ticks_usec()
						c.t.send(NetTransport.SERVER_PEER, NetMsg.hello(c.ticket), true)
				NetTransport.EV_PACKET:
					_on_packet(c, ev[2])
				NetTransport.EV_DISCONNECT:
					if c.state == "playing":
						c.state = "lost"
		if do_tick and c.state == "playing":
			_client_tick(c)
		if c.t != null and c.t.has_method("flush"):
			c.t.call("flush")
	if now - start_usec >= duration_usec:
		_finish()
		return true
	return false


func _client_tick(c: Client) -> void:
	c.local_tick += 1
	if c.local_tick >= c.next_change_tick:
		c.next_change_tick = c.local_tick + 3 + c.rng.range_n(25)
		c.seq += 1
		c.history.append([c.seq, 1 + c.rng.range_n(4)])
		if c.history.size() > NetMsg.INPUT_REDUNDANCY:
			c.history.pop_front()
		c.sent_at[c.seq] = Time.get_ticks_usec()
	var unacked := c.seq > c.acked
	if unacked or c.local_tick % 3 == 0:
		if not c.history.is_empty():
			c.t.send(NetTransport.SERVER_PEER, NetMsg.input(c.history), false)
	if c.local_tick % 30 == 0:
		c.t.send(NetTransport.SERVER_PEER, NetMsg.ping(NetMsg.PING, Time.get_ticks_msec()), false)


func _on_packet(c: Client, bytes: PackedByteArray) -> void:
	var now := Time.get_ticks_usec()
	var b := NetMsg.reader(bytes)
	var type := b.get_u8()
	match type:
		NetMsg.WELCOME:
			c.welcome_usec = now
			if c.reconnect_phase == 2:
				c.reconnect_phase = 3
				reconnect_results.append({"client": c.id, "rejoin_ms": (now - c.reconnect_start_usec) / 1000.0})
			else:
				join_ms.append((now - c.hello_usec) / 1000.0)
			c.state = "playing"
			c.last_snap_tick = -1
		NetMsg.SNAPSHOT:
			var tick := b.get_u32()
			var ack := b.get_u16()
			snaps += 1
			if c.last_snap_tick >= 0:
				if tick > c.last_snap_tick + 1:
					snaps_missing += tick - c.last_snap_tick - 1
				if tick > c.last_snap_tick:
					gap_ms.append((now - c.last_snap_usec) / 1000.0)
			if tick > c.last_snap_tick:
				c.last_snap_tick = tick
				c.last_snap_usec = now
			if ack > c.acked:
				for s in range(c.acked + 1, ack + 1):
					if c.sent_at.has(s):
						lat_ms.append((now - int(c.sent_at[s])) / 1000.0)
						c.sent_at.erase(s)
				c.acked = ack
		NetMsg.PONG:
			rtt_ms.append(Time.get_ticks_msec() - b.get_u32())
		NetMsg.EVENTS:
			events_msgs += 1
		NetMsg.MATCH_END:
			match_ends += 1
		NetMsg.REJECT:
			rejects += 1
			print("REJECT client %d: %s" % [c.id, b.get_utf8_string()])


## --reconnect=1: client 0 of every match vanishes at 40 % of the run and
## reconnects (new socket, same ticket) 5 s later.
func _reconnect_driver(c: Client, now: int) -> void:
	if args.get("reconnect", "0") != "1" or c.slot != 0:
		return
	var elapsed := now - start_usec
	if c.reconnect_phase == 0 and elapsed > duration_usec * 2 / 5 and c.state == "playing":
		c.t.call("drop_silently")
		c.t = null
		c.state = "dropped"
		c.reconnect_phase = 1
		c.reconnect_start_usec = now + 5000000
	elif c.reconnect_phase == 1 and now >= c.reconnect_start_usec:
		c.reconnect_phase = 2
		c.state = "connecting"
		var nk := _nk_info()
		c.t = _make_transport(c, nk[0], nk[1])


func _nk_info() -> Array:
	if transport_kind != "nakama":
		return ["", ""]
	return Array(FileAccess.get_file_as_string(args.get("nakama-info-file", "")).strip_edges().split(" "))


static func _pct(a: PackedFloat32Array, q: float) -> float:
	if a.is_empty():
		return -1.0
	var s := Array(a)
	s.sort()
	return snappedf(s[mini(s.size() - 1, int(q * s.size()))], 0.01)


func _finish() -> void:
	finished = true
	var secs := (Time.get_ticks_usec() - start_usec) / 1e6
	var ps := 0; var pr := 0; var ws := 0; var wr := 0; var pk_s := 0; var pk_r := 0
	var playing := 0
	for c in clients:
		if c.state == "playing":
			playing += 1
		if c.t == null:
			continue
		ps += c.t.payload_sent; pr += c.t.payload_recv
		pk_s += c.t.packets_sent; pk_r += c.t.packets_recv
		var w: Dictionary = c.t.wire_bytes()
		ws += int(w["sent"]); wr += int(w["recv"])
	var n := clients.size()
	var res := {
		"label": args.get("label", ""), "transport": transport_kind, "clients": n, "playing_at_end": playing,
		"duration_s": snappedf(secs, 0.1),
		"input_to_ack_ms": {"p50": _pct(lat_ms, 0.5), "p95": _pct(lat_ms, 0.95), "p99": _pct(lat_ms, 0.99), "n": lat_ms.size()},
		"rtt_ms": {"p50": _pct(rtt_ms, 0.5), "p95": _pct(rtt_ms, 0.95), "p99": _pct(rtt_ms, 0.99), "n": rtt_ms.size()},
		"snapshot_gap_ms": {"p50": _pct(gap_ms, 0.5), "p99": _pct(gap_ms, 0.99), "max": _pct(gap_ms, 1.0)},
		"snapshots": snaps, "snapshot_loss_pct": snappedf(100.0 * snaps_missing / maxi(1, snaps + snaps_missing), 0.01),
		"join_ms": {"p50": _pct(join_ms, 0.5), "max": _pct(join_ms, 1.0)},
		"per_client_down_Bps": {"payload": int(pr / secs / n), "wire": int(wr / secs / n)},
		"per_client_up_Bps": {"payload": int(ps / secs / n), "wire": int(ws / secs / n)},
		"packets_per_client_per_s": {"down": snappedf(pk_r / secs / n, 0.1), "up": snappedf(pk_s / secs / n, 0.1)},
		"events_msgs": events_msgs, "match_ends": match_ends, "rejects": rejects,
		"reconnects": reconnect_results,
	}
	var text := JSON.stringify(res)
	print("SWARM_RESULT " + text)
	if args.has("out"):
		FileAccess.open(args["out"], FileAccess.WRITE).store_string(text)
	for c in clients:
		if c.t:
			c.t.close()
	quit(0)
