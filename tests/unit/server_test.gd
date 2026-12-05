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


func _ticket(match_id: String, slot: int, players: int = 2, server_id: String = "srv", secret: String = SECRET, mode: int = MatchConfig.MODE_ARENA_FFA, version: int = SimVersion.SIM_VERSION) -> String:
	var c := MatchConfig.new()
	c.mode = mode
	c.sim_version = version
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


# --- Phase 3.6: mode 2 (Large Arena) on the Arena Server ----------------------

func test_mode2_ticket_creates_large_match() -> void:
	var ht := _host()
	var host: MatchHost = ht[0]
	var t: FakeTransport = ht[1]
	t.inbox = [[NetTransport.EV_PACKET, 2, NetMsg.hello(_ticket("L1", 0, 8, "srv", SECRET, MatchConfig.MODE_ARENA_TIMED))]]
	host.poll_network()
	check_eq(host.matches.size(), 1)
	var ms: ServerMatch = host.matches.get("L1")
	check(ms != null and ms.sim.level.width == 29 and ms.sim.level.height == 37, "mode 2 plays arena:large_v1")
	check(ms != null and ms.sim.config.ruleset.match_ticks == 5400 and ms.sim.state.pacs.size() == 8, "5 400 ticks, 8 pacs")
	check(t.types_for(2).has(NetMsg.WELCOME), "welcome sent")
	# mode 1 still plays the Small Arena map
	t.inbox = [[NetTransport.EV_PACKET, 3, NetMsg.hello(_ticket("S1", 0, 8))]]
	host.poll_network()
	var small: ServerMatch = host.matches.get("S1")
	check(small != null and small.sim.level.width == TestMazes.arena_8p().width and small.config.mode == MatchConfig.MODE_ARENA_FFA, "mode 1 unchanged")


func test_mode2_version_rules_on_the_server() -> void:
	var ht := _host()
	var host: MatchHost = ht[0]
	var t: FakeTransport = ht[1]
	t.inbox = [
		[NetTransport.EV_PACKET, 2, NetMsg.hello(_ticket("a", 0, 8, "srv", SECRET, MatchConfig.MODE_ARENA_TIMED, 2))],   # (v2, mode 2)
		[NetTransport.EV_PACKET, 3, NetMsg.hello(_ticket("b", 0, 8, "srv", SECRET, 3))],                                # unknown mode
		[NetTransport.EV_PACKET, 4, NetMsg.hello(_ticket("c", 0, 8, "srv", SECRET, MatchConfig.MODE_ARENA_TIMED, 5))],   # future version
		[NetTransport.EV_PACKET, 5, NetMsg.hello(_ticket("d", 0, 9, "srv", SECRET, MatchConfig.MODE_ARENA_TIMED))],      # 9 players
	]
	host.poll_network()
	check_eq(host.matches.size(), 0, "no match created")
	check_eq(host.rejected, 4, "all four rejected")


## One player joins (the other slots become bots at the join timeout), then
## leaves and a bot takes the slot over: 8 bots play to the end.
func _run_all_bots(ms: ServerMatch) -> int:
	ms.attach(0, 2, "u0")
	var now := ms.created_ms + ServerMatch.JOIN_TIMEOUT_MS + 1
	ms.tick(now)
	ms.detach_peer(2)
	ms.slot_disconnected_ms[0] = now
	now += ServerMatch.BOT_TAKEOVER_MS + 1
	var guard := 0
	while ms.phase != ServerMatch.Phase.ENDED and guard < 6000:
		ms.tick(now)
		guard += 1
	return now


## Headless server match, mode 2, 8 bots (design §7.2, 3.6): runs to 5 400
## ticks, ends by time, and the result is ordered by the mode's ranks().
func test_headless_mode2_match_8_bots() -> void:
	var c := MatchConfig.new()
	c.mode = MatchConfig.MODE_ARENA_TIMED
	c.player_count = 8
	c.seed = 3601
	var ms := ServerMatch.new("L", c, LevelCatalog.first_level(LevelCatalog.ARENA_LARGE))
	var start_items := ms.sim.state.items_left
	check_eq(ms.result().size(), 0, "no result before the end")
	var now := _run_all_bots(ms)
	check_eq(ms.bots.size(), 8, "8 bots")
	check_eq(ms.sim.state.tick, 5400, "5 400 ticks")
	check_eq(ms.sim.state.end_reason, GameMode.END_TIME, "ended by time")
	var res := ms.result()
	var ranks := ms.sim.mode.ranks(ms.sim)
	check_eq(res.size(), 8)
	var ordered := true
	for i in res.size():
		ordered = ordered and res[i]["rank"] == ranks[res[i]["slot"]]
		if i > 0:
			var a: Dictionary = res[i - 1]
			var b: Dictionary = res[i]
			ordered = ordered and a["rank"] <= b["rank"] and (a["score"] > b["score"] or (a["score"] == b["score"] and a["items"] >= b["items"]))
	check(ordered, "result ordered by ranks(): score, then items (%s)" % str(res.map(func(r: Dictionary) -> Array: return [r["slot"], r["rank"], r["score"], r["items"]])))
	var total := 0
	for r in res:
		total += r["items"]
	check(total > 0 and total + ms.sim.state.items_left == start_items, "items: collected + left = %d" % start_items)
	# the same match offline (same seed, same bots) gives the same result
	var again := ServerMatch.new("L2", c, LevelCatalog.first_level(LevelCatalog.ARENA_LARGE))
	_run_all_bots(again)
	check_eq(again.sim.state.hash_hex(), ms.sim.state.hash_hex(), "deterministic")
	check_eq(again.result(), res, "same result")


## Phase 4.6: backfill / takeover bots use profiles from version 4; the
## Phase 3 server bot stays for versions 2/3.
func test_server_bot_by_version() -> void:
	var cfg := MatchConfig.new()
	cfg.mode = MatchConfig.MODE_ARENA_TIMED
	cfg.seed = 9
	var b := ServerMatch.server_bot(cfg, 3)
	check(b is UtilityBot, "v4: UtilityBot")
	check_eq((b as UtilityBot).profile.skill, BotProfile.Skill.NORMAL)
	check_eq((b as UtilityBot).profile.style, 3 % BotProfile.Style.size(), "style by slot")
	cfg.sim_version = 3
	check(ServerMatch.server_bot(cfg, 3) is SimpleBot, "v3: the Phase 3 server bot")
