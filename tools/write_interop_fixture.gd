extends SceneTree
## Writes a GDScript-signed ticket for pacman-backend's Go interop test.
func _initialize() -> void:
	var c := MatchConfig.new()
	c.seed = 42; c.player_count = 8
	var tk := MatchTicket.sign({"v": 1, "kid": 1, "match_id": "interop-match", "user_id": "user-gd", "slot": 5,
		"server_id": "interop-server", "cfg": Marshalls.raw_to_base64(c.to_bytes()), "exp": 4102444800, "nonce": 2},
		"interop-test-secret".to_utf8_buffer())
	FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE).store_string(tk + "\n")
	quit(0)
