extends TestCase
## Arena Server logic without sockets: in-memory transport.

const SECRET := "unit-secret"


class FakeTransport extends NetTransport:
	var inbox: Array = []            # events to deliver on next poll
	var outbox: Array = []           # [peer, bytes, reliable]
	var dropped: Array = []

	func poll() -> Array:
		var out := inbox
		inbox = []
		return out

	func send(peer: int, bytes: PackedByteArray, reliable: bool) -> void:
		outbox.append([peer, bytes, reliable])

	func disconnect_peer(peer: int) -> void:
		dropped.append(peer)

	func types_for(peer: int) -> Array:
		return outbox.filter(func(o: Array) -> bool: return o[0] == peer).map(func(o: Array) -> int: return (o[1] as PackedByteArray)[0])


func _ticket(match_id: String, slot: int, players: int = 2, server_id: String = "srv", secret: String = SECRET) -> String:
	var c := MatchConfig.new()
	c.player_count = players
	c.seed = 77
	return MatchTicket.sign({"v": 1, "kid": 1, "match_id": match_id, "user_id": "u%d" % slot, "slot": slot,
		"server_id": server_id, "cfg": Marshalls.raw_to_base64(c.to_bytes()),
		"exp": int(Time.get_unix_time_from_system()) + 60, "nonce": slot}, secret.to_utf8_buffer())


func _host() -> Array:
	var t := FakeTransport.new()
	return [MatchHost.new(t, SECRET.to_utf8_buffer(), "srv"), t]


func test_valid_ticket_creates_match_and_welcomes() -> void:
	var ht := _host()
	var host: MatchHost = ht[0]
	var t: FakeTransport = ht[1]
	t.inbox = [[NetTransport.EV_CONNECT, 2, PackedByteArray()], [NetTransport.EV_PACKET, 2, NetMsg.hello(_ticket("m1", 0))]]
	host.poll_network()
	check_eq(host.matches.size(), 1)
	check(t.types_for(2).has(NetMsg.WELCOME), "welcome sent")


func test_bad_tickets_are_rejected() -> void:
	var ht := _host()
	var host: MatchHost = ht[0]
	var t: FakeTransport = ht[1]
	t.inbox = [
		[NetTransport.EV_PACKET, 2, NetMsg.hello(_ticket("m1", 0, 2, "srv", "wrong-secret"))],
		[NetTransport.EV_PACKET, 3, NetMsg.hello(_ticket("m1", 0, 2, "other-server"))],
		[NetTransport.EV_PACKET, 4, NetMsg.hello("not-a-ticket")],
		[NetTransport.EV_PACKET, 5, PackedByteArray([NetMsg.SNAPSHOT, 1, 2, 3])],   # clients may not send this
	]
	host.poll_network()
	check_eq(host.matches.size(), 0)
	check_eq(host.rejected, 3)
	check(t.types_for(5).is_empty(), "non-whitelisted message ignored silently")


func test_second_connection_for_slot_replaces_first() -> void:
	var ht := _host()
	var host: MatchHost = ht[0]
	var t: FakeTransport = ht[1]
	t.inbox = [[NetTransport.EV_PACKET, 2, NetMsg.hello(_ticket("m1", 1))], [NetTransport.EV_PACKET, 3, NetMsg.hello(_ticket("m1", 1))]]
	host.poll_network()
	check_eq(t.dropped, [2])
	var ms: ServerMatch = host.matches["m1"]
	check_eq(ms.slot_peer[1], 3)


func test_empty_match_is_aborted_and_removed() -> void:
	var c := MatchConfig.new()
	c.player_count = 2
	var ms := ServerMatch.new("m", c, TestMazes.arena_8p())
	ms.tick(ms.created_ms + ServerMatch.JOIN_TIMEOUT_MS + 1)
	check_eq(ms.phase, ServerMatch.Phase.ABORTED)


func test_missing_players_become_bots_after_join_timeout() -> void:
	var c := MatchConfig.new()
	c.player_count = 3
	var ms := ServerMatch.new("m", c, TestMazes.arena_8p())
	ms.attach(0, 2, "u0")
	ms.tick(ms.created_ms + ServerMatch.JOIN_TIMEOUT_MS + 1)
	check_eq(ms.phase, ServerMatch.Phase.RUNNING)
	check_eq(ms.bots.keys().size(), 2)


func test_disconnect_bot_takeover_then_abandon() -> void:
	var c := MatchConfig.new()
	c.player_count = 2
	var ms := ServerMatch.new("m", c, TestMazes.arena_8p())
	ms.attach(0, 2, "u0")
	ms.attach(1, 3, "u1")
	var now := ms.created_ms
	ms.tick(now)
	ms.detach_peer(2)
	ms.slot_disconnected_ms[0] = now
	ms.tick(now + ServerMatch.BOT_TAKEOVER_MS + 1)
	check(ms.bots.has(0), "bot takes over a disconnected slot")
	ms.attach(0, 4, "u0")
	check(not ms.bots.has(0), "player gets the slot back on reconnect")
	ms.detach_peer(4)
	ms.detach_peer(3)
	ms.slot_disconnected_ms[0] = now
	ms.slot_disconnected_ms[1] = now
	ms.tick(now + ServerMatch.GRACE_MS + 1)
	check_eq(ms.phase, ServerMatch.Phase.ABORTED, "abandoned match")
