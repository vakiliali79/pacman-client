extends SceneTree
## Writes GDScript-signed tickets for pacman-backend's Go interop test:
##   godot --headless -s tools/write_interop_fixture.gd -- <pacman-backend>/testdata
## ticket_from_gdscript.txt (current version, mode 1) and
## ticket_from_gdscript_mode2.txt (current version, mode 2). The version 2
## fixture (ticket_from_gdscript_v2.txt) is kept as written by 0.2.x, and the
## version 3 ones (*_v3*.txt) as written by 0.3.0.
func _initialize() -> void:
	var dir := OS.get_cmdline_user_args()[0]
	for f in [["ticket_from_gdscript.txt", MatchConfig.MODE_ARENA_FFA], ["ticket_from_gdscript_mode2.txt", MatchConfig.MODE_ARENA_TIMED]]:
		var c := MatchConfig.new()
		c.mode = f[1]
		c.seed = 42; c.player_count = 8
		var tk := MatchTicket.sign({"v": 1, "kid": 1, "match_id": "interop-match", "user_id": "user-gd", "slot": 5,
			"server_id": "interop-server", "cfg": Marshalls.raw_to_base64(c.to_bytes()), "exp": 4102444800, "nonce": 2},
			"interop-test-secret".to_utf8_buffer())
		FileAccess.open(dir.path_join(f[0]), FileAccess.WRITE).store_string(tk + "\n")
	quit(0)
