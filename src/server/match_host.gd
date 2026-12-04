class_name MatchHost
extends RefCounted
## Hosts many ServerMatch instances on ONE transport/port in one process.
## Matches are created lazily from the signed config inside the first valid
## ticket (docs/05 §2), so Nakama never has to push anything to this process.

var transport: NetTransport
var secret: PackedByteArray
var server_id: String
var matches: Dictionary = {}        ## match_id -> ServerMatch
var peer_slot: Dictionary = {}      ## peer -> [match_id, slot]
## Level for modes 0 and 1 (Small Arena map); mode 2 always plays the Large
## Arena map (level_for).
var level_factory: Callable = TestMazes.arena_8p
var tick_hz := Simulation.HZ
var _accum_usec := 0
var _last_usec := 0
var tick_usec_samples := PackedInt32Array()
var log_events := false
var finished_matches := 0
var rejected := 0
var on_match_removed: Callable
var refuse_new_matches := false
var aborted_matches := 0
var peer_last_ms: Dictionary = {}   ## peer -> last packet time (disconnect detection stats)
var lost_silence_ms := PackedInt32Array()


func _init(t: NetTransport, ticket_secret: PackedByteArray, id: String) -> void:
	transport = t
	secret = ticket_secret
	server_id = id
	_last_usec = Time.get_ticks_usec()


func poll_network() -> void:
	for ev: Array in transport.poll():
		var kind: int = ev[0]
		var peer: int = ev[1]
		match kind:
			NetTransport.EV_DISCONNECT:
				_on_disconnect(peer)
			NetTransport.EV_PACKET:
				peer_last_ms[peer] = Time.get_ticks_msec()
				_on_packet(peer, ev[2])


func _on_disconnect(peer: int) -> void:
	if peer_last_ms.has(peer):
		var silence := Time.get_ticks_msec() - int(peer_last_ms[peer])
		lost_silence_ms.append(silence)
		print("PEER_LOST peer=%d silence_ms=%d" % [peer, silence])
		peer_last_ms.erase(peer)
	if peer_slot.has(peer):
		var ms: ServerMatch = matches.get(peer_slot[peer][0])
		if ms:
			ms.detach_peer(peer)
		peer_slot.erase(peer)


func _on_packet(peer: int, bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	var type := bytes[0]
	if type == NetMsg.INPUT:
		var ps: Array = peer_slot.get(peer, [])
		if ps.is_empty():
			return
		var ms: ServerMatch = matches.get(ps[0])
		if ms:
			ms.on_input(ps[1], bytes)
	elif type == NetMsg.PING:
		var b := NetMsg.reader(bytes); b.get_u8()
		transport.send(peer, NetMsg.ping(NetMsg.PONG, b.get_u32()), false)
	elif type == NetMsg.HELLO:
		_on_hello(peer, bytes)
	# every other type from a client is ignored (whitelist)


func _on_hello(peer: int, bytes: PackedByteArray) -> void:
	var b := NetMsg.reader(bytes)
	b.get_u8()
	if b.get_u16() != SimVersion.PROTOCOL_VERSION:
		_reject(peer, "protocol")
		return
	var t := MatchTicket.verify(b.get_utf8_string(), secret, server_id, int(Time.get_unix_time_from_system()))
	if t == null:
		_reject(peer, "ticket")
		return
	var ms: ServerMatch = matches.get(t.match_id)
	if ms == null and refuse_new_matches:
		_reject(peer, "draining")
		return
	if ms == null:
		var lvl := level_for(t.config)
		if t.config.player_count < 1 or t.config.player_count > lvl.pac_spawns.size():
			_reject(peer, "config")
			return
		ms = ServerMatch.new(t.match_id, t.config, lvl)
		matches[t.match_id] = ms
	elif ms.config.to_bytes() != t.config.to_bytes():
		_reject(peer, "config")
		return
	if ms.phase == ServerMatch.Phase.ENDED:
		_reject(peer, "ended")
		return
	var old := ms.attach(t.slot, peer, t.user_id)
	if old != -1 and old != peer:
		peer_slot.erase(old)
		transport.disconnect_peer(old)    # newer connection for the same slot wins
	peer_slot[peer] = [t.match_id, t.slot]
	transport.send(peer, NetMsg.welcome(t.slot, ms.sim), true)


## The level a signed config is played on: mode 2 (Large Arena) on
## `arena:large_v1`; other modes on level_factory (the Small Arena map).
func level_for(cfg: MatchConfig) -> LevelData:
	if cfg.mode == MatchConfig.MODE_ARENA_TIMED:
		return LevelCatalog.first_level(LevelCatalog.ARENA_LARGE)
	return level_factory.call()


func _reject(peer: int, reason: String) -> void:
	rejected += 1
	transport.send(peer, NetMsg.reject(reason), true)


## Advances all matches on a fixed 30 Hz schedule (bounded catch-up).
func update() -> void:
	poll_network()
	var now := Time.get_ticks_usec()
	_accum_usec += now - _last_usec
	_last_usec = now
	var period := 1000000 / tick_hz
	var steps := 0
	while _accum_usec >= period and steps < 3:
		_accum_usec -= period
		steps += 1
		_tick_all()
	if _accum_usec > period * 3:
		_accum_usec = 0     # overrun: drop time rather than spiral
	if transport.has_method("flush"):
		transport.call("flush")


func _tick_all() -> void:
	var t0 := Time.get_ticks_usec()
	var now_ms := Time.get_ticks_msec()
	for id: String in matches.keys():
		var ms: ServerMatch = matches[id]
		var evs := ms.tick(now_ms)
		if ms.phase == ServerMatch.Phase.ABORTED:
			matches.erase(id)        # nobody ever joined / everyone left for good
			aborted_matches += 1
			if on_match_removed.is_valid():
				on_match_removed.call(id)
			continue
		if ms.phase == ServerMatch.Phase.WAITING:
			continue
		if not ms.end_sent:
			var snap := NetMsg.snapshot(ms.sim, 0)
			var ev_bytes := NetMsg.events(ms.sim.state.tick, evs) if not evs.is_empty() else PackedByteArray()
			for s in ms.config.player_count:
				var p := ms.slot_peer[s]
				if p == -1:
					continue
				snap.encode_u16(5, ms.slot_last_seq[s] & 0xFFFF)
				transport.send(p, snap, false)
				if not ev_bytes.is_empty():
					transport.send(p, ev_bytes, true)
				if ms.phase == ServerMatch.Phase.ENDED:
					transport.send(p, NetMsg.match_end(ms.sim), true)
			ms.end_sent = ms.phase == ServerMatch.Phase.ENDED
		if ms.phase == ServerMatch.Phase.ENDED and now_ms - ms.ended_ms > 3000:
			for s in ms.config.player_count:
				if ms.slot_peer[s] != -1:
					peer_slot.erase(ms.slot_peer[s])
			matches.erase(id)      # finished match cleanup
			finished_matches += 1
			if on_match_removed.is_valid():
				on_match_removed.call(id)
	tick_usec_samples.append(Time.get_ticks_usec() - t0)


func player_count() -> int:
	var n := 0
	for ms: ServerMatch in matches.values():
		n += ms.joined_count()
	return n


func stats() -> Dictionary:
	var players := 0
	var sim_usec := 0
	var sim_steps := 0
	for ms: ServerMatch in matches.values():
		players += ms.joined_count()
		sim_usec += ms.step_usec_total
		sim_steps += ms.steps
	var s := tick_usec_samples.duplicate()
	s.sort()
	var pick := func(q: float) -> int: return s[mini(s.size() - 1, int(q * s.size()))] if s.size() > 0 else 0
	return {
		"matches": matches.size(), "players": players, "finished": finished_matches, "aborted": aborted_matches, "rejected": rejected,
		"tick_all_us_p50": pick.call(0.5), "tick_all_us_p99": pick.call(0.99), "tick_all_us_max": pick.call(1.0),
		"sim_step_us_avg": (sim_usec / sim_steps) if sim_steps > 0 else 0,
		"payload_sent": transport.payload_sent, "payload_recv": transport.payload_recv,
		"packets_sent": transport.packets_sent, "packets_recv": transport.packets_recv,
		"wire": transport.wire_bytes(),
		"disconnect_detect_ms": Array(lost_silence_ms),
	}
