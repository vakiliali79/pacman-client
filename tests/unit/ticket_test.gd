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


func test_verifies_ticket_signed_by_go() -> void:
	var tk := FileAccess.get_file_as_string("res://tests/fixtures/ticket_from_go.txt").strip_edges()
	var t := MatchTicket.verify(tk, SECRET.to_utf8_buffer(), "interop-server", 1700000000)
	check(t != null, "Go-signed ticket must verify")
	if t:
		check_eq([t.match_id, t.slot, t.config.seed, t.config.player_count], ["interop-match", 6, 42, 8])
