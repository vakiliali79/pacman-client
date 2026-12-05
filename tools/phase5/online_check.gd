extends SceneTree
## Phase 5.6 integration check: the real client services (NakamaService +
## NakamaBackend + the vendored Nakama client) against a running server.
##
##   pacman-backend/deploy/scripts/dev_up.sh
##   godot --headless -s tools/phase5/online_check.gd -- [--url=http://127.0.0.1:7350] [--out=FILE]
##
## A test certificate authority (e.g. Caddy's local CA for https://localhost)
## must be trusted at engine start: put
##   [network]
##   tls/certificate_bundle_override="/path/root.crt"
## in a temporary override.cfg next to project.godot. A real dev VPS uses
## Let's Encrypt, which the engine's bundle already trusts.
##
## Uses a fresh storage folder under user:// for each run. Exit code 0 when
## every step passes.

var _url := "http://127.0.0.1:7350"
var _out := ""
var _steps := []
var _failed := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--url="):
			_url = a.trim_prefix("--url=")
		elif a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
	_run.call_deferred()


func _step(name: String, ok: bool, detail: String = "") -> void:
	_steps.append({"step": name, "ok": ok, "detail": detail})
	if not ok:
		_failed += 1
	print("%s %s %s" % ["PASS" if ok else "FAIL", name, detail])


func _service(dir: String, version: String = "0.5.0", url: String = _url) -> NakamaService:
	var s := NakamaService.new()
	s.store_dir = dir
	s.client_version = version
	root.add_child(s)
	s.setup(ServerProfile.custom(url))
	return s


func _run() -> void:
	var dir := "user://online_check_%d" % Time.get_unix_time_from_system()
	var s := _service(dir)
	var st := await s.start()
	_step("sign in", st == NakamaService.State.ONLINE and s.sign_ins == 1, "state %s, server %s, min %s" % [s.state_name(), s.server.url(), s.config.min_client_version])
	_step("remote config", s.config.sim_version == 4 and not s.config.feature("google_link"), "sim_version %d, google_link %s" % [s.config.sim_version, s.config.feature("google_link")])

	var prof := ProfileService.new(s)
	var r := await prof.fetch()
	_step("profile_get", r.ok and int(prof.profile.get("account_level", 0)) == 1, str(prof.profile.get("user_id", r.message)))
	var name := "Check %d" % (randi() % 10000)
	r = await prof.update({"display_name": name, "country": "DE"})
	_step("profile_update", r.ok and prof.profile.get("display_name") == name and prof.profile.get("country") == "DE", r.message)
	r = await prof.update({"display_name": "ab"})
	_step("bad name refused locally", not r.ok and r.message.contains("3 to 20"))
	r = await prof.update({"equipped_skin": "gold"})
	_step("server refusal passed on", not r.ok and r.message.contains("not unlocked"), r.message)

	var t0 := s.token
	var ok := await s.refresh_now()
	r = await prof.fetch()
	_step("forced refresh", ok and s.refreshes == 1 and r.ok and prof.profile.get("display_name") == name, "token changed: %s" % (s.token != t0))

	# The device clock jumps past the session expiry (app slept for hours).
	s.now_fn = func() -> int: return int(Time.get_unix_time_from_system()) + 3 * 3600
	r = await prof.fetch()
	_step("refresh after expiry", r.ok and s.refreshes == 2 and s.sign_ins == 1, "refreshes %d, sign-ins %d" % [s.refreshes, s.sign_ins])
	s.now_fn = func() -> int: return int(Time.get_unix_time_from_system())

	# The server rejects the session token: refresh and retry once.
	s.token = "x.e30.y"
	r = await prof.fetch()
	_step("rejected session recovers", r.ok and s.refreshes == 3, "refreshes %d" % s.refreshes)

	# App restart: the stored session is reused without signing in.
	var uid := s.user_id
	var s2 := _service(dir)
	st = await s2.start()
	_step("restart reuses session", st == NakamaService.State.ONLINE and s2.sign_ins == 0 and s2.refreshes == 0 and s2.user_id == uid)

	# Session forgotten: same device id gives the same account.
	s2.sign_out()
	st = await s2.start()
	_step("sign-out then sign-in: same account", st == NakamaService.State.ONLINE and s2.sign_ins == 1 and s2.user_id == uid)

	var old := _service(dir + "_old", "0.4.1")
	st = await old.start()
	_step("old build refused", st == NakamaService.State.UPDATE_REQUIRED, old.last_error)

	var gone := _service(dir + "_gone", "0.5.0", "http://127.0.0.1:9")
	st = await gone.start()
	_step("unreachable server", st == NakamaService.State.UNAVAILABLE, gone.last_error)

	print("online_check: %d steps, %d failed" % [_steps.size(), _failed])
	if _out != "":
		var f := FileAccess.open(_out, FileAccess.WRITE)
		f.store_string(JSON.stringify({"server": _url, "engine": Engine.get_version_info()["string"],
				"client_version": "0.5.0", "steps": _steps, "failed": _failed}, " ", false))
	for d in [dir, dir + "_old", dir + "_gone"]:
		for f in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(d + "/" + f)
		DirAccess.remove_absolute(d)
	quit(1 if _failed > 0 else 0)
