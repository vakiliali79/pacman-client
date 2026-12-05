extends TestCase
## Ticket signing/verification, including a ticket signed by the Go Nakama
## module (fixture copied from pacman-backend/testdata/ticket_from_go.txt).

const SECRET := "interop-test-secret"


func _cfg() -> MatchConfig:
	var c := MatchConfig.new()
	c.seed = 0x123456789ABC
	c.player_count = 8
	c.ghost_count = 4
	return c


func test_config_bytes_match_go_encoding() -> void:
	check_eq(Array(_cfg().to_bytes()), [SimVersion.SIM_VERSION, 0, 1, 0xBC, 0x9A, 0x78, 0x56, 0x34, 0x12, 0, 0, 8, 4])


func test_sign_verify_and_reject() -> void:
	var payload := {"v": 1, "kid": 1, "match_id": "m1", "user_id": "u", "slot": 2, "server_id": "s1",
		"cfg": Marshalls.raw_to_base64(_cfg().to_bytes()), "exp": 2000, "nonce": 1}
	var tk := MatchTicket.sign(payload, SECRET.to_utf8_buffer())
	var ok := MatchTicket.verify(tk, SECRET.to_utf8_buffer(), "s1", 1000)
	check(ok != null and ok.slot == 2 and ok.config.player_count == 8, "valid ticket")
	check(MatchTicket.verify(tk, "wrong".to_utf8_buffer(), "s1", 1000) == null, "wrong secret")
	check(MatchTicket.verify(tk, SECRET.to_utf8_buffer(), "s1", 3000) == null, "expired")
	check(MatchTicket.verify(tk, SECRET.to_utf8_buffer(), "other-server", 1000) == null, "other server")
	check(MatchTicket.verify("garbage", SECRET.to_utf8_buffer(), "", 1000) == null, "garbage")
	payload["slot"] = 9
	check(MatchTicket.verify(MatchTicket.sign(payload, SECRET.to_utf8_buffer()), SECRET.to_utf8_buffer(), "s1", 1000) == null, "slot out of range")


func _go_ticket(file: String) -> MatchTicket:
	var tk := FileAccess.get_file_as_string("res://tests/fixtures/" + file).strip_edges()
	return MatchTicket.verify(tk, SECRET.to_utf8_buffer(), "interop-server", 1700000000)


## Interop (design §4.6, §7.2 step 3.6): tickets signed by the Go module
## (copied from pacman-backend/testdata). Current-version (4) and kept
## version 3 tickets, mode 1 and mode 2, parse; the kept version 2 mode 1
## ticket still follows §4.2 (accepted, same rules); a handcrafted (v2,
## mode 2) ticket is rejected.
func test_verifies_ticket_signed_by_go() -> void:
	for f in [["ticket_from_go.txt", MatchConfig.MODE_ARENA_FFA, SimVersion.SIM_VERSION], ["ticket_from_go_mode2.txt", MatchConfig.MODE_ARENA_TIMED, SimVersion.SIM_VERSION],
			["ticket_from_go_v3.txt", MatchConfig.MODE_ARENA_FFA, 3], ["ticket_from_go_v3_mode2.txt", MatchConfig.MODE_ARENA_TIMED, 3]]:
		var t := _go_ticket(f[0])
		check(t != null, "%s must verify" % f[0])
		if t:
			check_eq([t.match_id, t.slot, t.config.seed, t.config.player_count, t.config.sim_version, t.config.mode],
					["interop-match", 6, 42, 8, f[2], f[1]], f[0])
			check_eq(t.config.ruleset.ghost_tier, 1 if f[2] >= 4 else -1, "%s: Normal preset of its version" % f[0])
			if t.config.mode == MatchConfig.MODE_ARENA_TIMED:
				check_eq(t.config.ruleset.match_ticks, 5400, "mode 2 ruleset from the ticket")
	var v2 := _go_ticket("ticket_from_go_v2.txt")
	check(v2 != null and v2.config.sim_version == 2 and v2.config.mode == MatchConfig.MODE_ARENA_FFA, "v2 mode 1 ticket: accepted (design §4.2)")
	check(_go_ticket("ticket_from_go_v2_mode2.txt") == null, "(v2, mode 2) ticket rejected")
	check_eq(SimVersion.check(2, MatchConfig.MODE_ARENA_TIMED), SimVersion.ERR_MODE_NOT_IN_VERSION)
