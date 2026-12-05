extends TestCase
## Phase 5.6: the online services against an in-memory server
## (tests/fixtures/fake_online_backend.gd): sign-in, stored session reuse,
## refresh before expiry, re-sign-in when the server rejects the session,
## minimum version, unreachable server, and the pure helpers.

var _dirs: Array[String] = []


func _service(fake: FakeOnlineBackend, dir: String = "") -> NakamaService:
	if dir == "":
		dir = "user://test_online_%d_%d" % [Time.get_ticks_usec(), randi()]
		_dirs.append(dir)
	var s := NakamaService.new()
	s.store_dir = dir
	s.client_version = "0.5.0"
	s.now_fn = fake.clock()
	s.setup(ServerProfile.dev(), fake)
	return s


func _cleanup(services: Array) -> void:
	for s in services:
		s.free()
	for d in _dirs:
		for f in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(d + "/" + f)
		DirAccess.remove_absolute(d)
	_dirs.clear()


func test_sign_in_then_reuse_stored_session() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	var a := _service(fake)
	check_eq(await a.start(), NakamaService.State.ONLINE, "first start online")
	check_eq(fake.count("auth"), 1, "one device sign-in")
	check_eq(fake.last_vars.get("client_version"), "0.5.0", "sign-in sends client_version")
	check_eq(a.config.sim_version, 4, "remote config read")
	check(a.config.update_available("0.5.0"), "latest 0.5.1 > 0.5.0: update hint")
	var uid := a.user_id
	# A new instance (app restart) with the same storage reuses the session.
	var b := _service(fake, a.store_dir)
	check_eq(await b.start(), NakamaService.State.ONLINE, "restart online")
	check_eq(fake.count("auth"), 1, "no second sign-in")
	check_eq(fake.count("refresh"), 0, "no refresh needed")
	check_eq(b.user_id, uid, "same user")
	var r := await b.call_rpc("profile_get")
	check(r.ok and r.data.user_id == uid, "rpc with the stored session")
	_cleanup([a, b])
	finished = true


func test_refresh_before_expiry() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	var s := _service(fake)
	await s.start()
	var uid := s.user_id
	var old := s.token
	fake.now += FakeOnlineBackend.TOKEN_TTL - NakamaService.REFRESH_MARGIN + 10 # inside the margin
	var r := await s.call_rpc("profile_get")
	check(r.ok, "rpc after refresh")
	check_eq(fake.count("refresh"), 1, "refreshed once")
	check_eq(fake.count("auth"), 1, "no new sign-in")
	check(s.token != old and s.user_id == uid, "new token, same user")
	check_eq(fake.last_vars.get("client_version"), "0.5.0", "refresh sends client_version")
	# Well after expiry (app in background for hours): refresh, not sign-in.
	fake.now += 5 * 3600
	check(( await s.call_rpc("profile_get")).ok, "rpc after expiry")
	check_eq(fake.count("refresh"), 2, "refreshed again")
	check_eq(fake.count("auth"), 1, "still one sign-in")
	_cleanup([s])
	finished = true


func test_rejected_session_retries_once() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	var s := _service(fake)
	await s.start()
	fake.revoked[s.token] = true # server no longer accepts the session token
	var r := await s.call_rpc("profile_get")
	check(r.ok, "recovered after the 401")
	check_eq(fake.count("refresh"), 1, "refreshed after the 401")
	check_eq(fake.count("rpc:profile_get"), 2, "retried exactly once")
	# Refresh token refused too: falls back to device sign-in, same account.
	var uid := s.user_id
	fake.revoked[s.token] = true
	fake.revoked[s.refresh_token] = true
	r = await s.call_rpc("profile_get")
	check(r.ok and s.user_id == uid, "device sign-in gives the same account")
	check_eq(fake.count("auth"), 2, "second sign-in")
	_cleanup([s])
	finished = true


func test_refresh_token_expired_signs_in() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	var s := _service(fake)
	await s.start()
	var uid := s.user_id
	fake.now += FakeOnlineBackend.REFRESH_TTL + 1
	check_eq(await s.start(), NakamaService.State.ONLINE, "online again")
	check_eq(fake.count("refresh"), 0, "expired refresh token not sent")
	check_eq(fake.count("auth"), 2, "signed in again")
	check_eq(s.user_id, uid, "same account")
	_cleanup([s])
	finished = true


func test_update_required() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	fake.min_version = "0.6.0"
	var s := _service(fake)
	check_eq(await s.start(), NakamaService.State.UPDATE_REQUIRED, "server refuses 0.5.0")
	var before := fake.calls.size()
	check(not ( await s.call_rpc("profile_get")).ok, "no rpc while update is required")
	check_eq(fake.calls.size(), before, "nothing sent")
	# The server still accepts the build but the remote config asks for newer.
	var fake2 := FakeOnlineBackend.new()
	fake2.config_min_version = "0.6.0"
	var s2 := _service(fake2)
	check_eq(await s2.start(), NakamaService.State.UPDATE_REQUIRED, "config minimum newer than the build")
	_cleanup([s, s2])
	finished = true


func test_unreachable_then_recovers() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	fake.reachable = false
	var s := _service(fake)
	check_eq(await s.start(), NakamaService.State.UNAVAILABLE, "unreachable")
	check(s.last_error != "", "reason kept")
	fake.reachable = true
	check_eq(await s.start(), NakamaService.State.ONLINE, "retry succeeds")
	fake.reachable = false
	var r := await s.call_rpc("profile_get")
	check(not r.ok and OnlineBackend.is_unreachable(r), "rpc reports no response")
	check_eq(s.state, NakamaService.State.UNAVAILABLE, "state follows")
	fake.reachable = true
	check(( await s.call_rpc("profile_get")).ok and s.is_online(), "back online on the next call")
	_cleanup([s])
	finished = true


func test_disabled_without_server() -> void:
	finished = false
	var s := NakamaService.new()
	s.setup(ServerProfile.prod()) # no production server in Phase 5
	check_eq(await s.start(), NakamaService.State.DISABLED, "prod not configured: disabled")
	check(not ( await s.call_rpc("profile_get")).ok, "no calls")
	s.free()
	finished = true


func test_profile_service() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	var s := _service(fake)
	await s.start()
	var p := ProfileService.new(s)
	var got := []
	p.changed.connect(func(d: Dictionary) -> void: got.append(d))
	check(( await p.fetch()).ok and p.profile.account_level == 1, "fetch")
	check(( await p.update({"display_name": "Maze Fox"})).ok and p.profile.display_name == "Maze Fox", "update")
	var bad := await p.update({"display_name": "ab"})
	check(not bad.ok and bad.message.contains("3 to 20"), "checked locally")
	check_eq(fake.count("rpc:profile_update"), 1, "invalid name not sent")
	var refused := await p.update({"xp": 5})
	check(not refused.ok and refused.message == "bad payload", "server refusal passed on")
	check_eq(got.size(), 2, "changed emitted for fetch and update")
	_cleanup([s])
	finished = true


func test_display_name_rules_match_server() -> void:
	# The same cases as pacman-backend internal/auth TestValidateDisplayName.
	var ok := ["Ali", "pac_runner-7", "J. Doe", "علی ۷", "Ábel", "abcdefghijklmnopqrst", "Пакман"]
	for n in ok:
		check_eq(ProfileService.validate_display_name(n), "", "accepts %s" % n)
	var bad := {"ab": "3 to 20", "abcdefghijklmnopqrstu": "3 to 20", " Ali": "space", "Ali ": "space",
			"A  li": "space", "Ali!": "letters", "Ali​": "letters", "Ali\n": "letters", "1234": "letters",
			"---": "letters", "TheAdmin": "reserved", "Official Pac": "reserved"}
	for n in bad:
		check(ProfileService.validate_display_name(n).contains(bad[n]), "refuses %s" % n.c_escape())


func test_server_profile_parsing() -> void:
	var p := ServerProfile.custom("http://192.168.1.20:7350")
	check(p != null and p.host == "192.168.1.20" and p.port == 7350 and p.scheme == "http", "LAN http")
	p = ServerProfile.custom("https://dev.example.org/")
	check(p != null and p.port == 443 and p.scheme == "https" and p.url() == "https://dev.example.org:443", "https default port")
	for bad in ["", "ftp://x", "http://", "http://a b", "http://x:99999", "http://x:1:2", "http://u@x", "http://x/path", "x:7350"]:
		check(ServerProfile.custom(bad) == null, "refuses %s" % bad)
	check(ServerProfile.dev().configured() and not ServerProfile.prod().configured(), "dev configured, prod not yet")
	p = ServerProfile.custom(ServerProfile.DEV_HTTP_URL)
	check(p != null and p.scheme == "http" and p.host == "193.5.44.49" and p.port == 80, "dev HTTP server: port 80")


func test_dev_http_defaults_only_in_dev_http_build() -> void:
	# The test runner is not the dev_http build: nothing points at the VPS.
	check(not ServerProfile.dev_http_build(), "no dev_http feature here")
	check_eq(Online.default_custom_url(), "", "no pre-filled VPS URL")


func test_session_token_and_config() -> void:
	var t := FakeOnlineBackend._jwt({"uid": "u-1", "exp": 1800007200})
	check_eq(SessionToken.user_id(t), "u-1", "uid")
	check_eq(SessionToken.expires_at(t), 1800007200, "exp")
	check_eq(SessionToken.expires_at("garbage"), 0, "bad token")
	var c := RemoteConfig.from_json('{"min_client_version":"0.5.0","update_url":"http://x","features":{"a":true}}')
	check(c.update_url == "" and c.feature("a") and not c.feature("google_link"), "http url dropped, unknown feature off")
	check(not RemoteConfig.from_json("nonsense").feature("a"), "bad json: defaults")
