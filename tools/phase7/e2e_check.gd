extends SceneTree
## Phase 7 end-to-end check against a running stack (pacman-backend
## deploy/scripts/dev_up.sh): the real client services submit real games,
## the real verifier worker (src/server/verify_main.gd, a second Godot
## process) re-simulates them, and the client reads XP, stats and
## achievements back. Then account transfer to a second device, friends and
## account deletion.
##
##   ARENA_HTTP_KEY=... godot --headless -s tools/phase7/e2e_check.gd -- [--url=http://127.0.0.1:7350] [--out=FILE] [--seed=N]
##
## Exit code 0 when every step passes.

var _url := "http://127.0.0.1:7350"
var _out := ""
var _steps := []
var _failed := 0
## Game seeds start here; a new base each run, because the server accepts a
## replay only once (identical seeds give identical replays). --seed=N repeats.
var _seed := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--url="):
			_url = a.trim_prefix("--url=")
		elif a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
		elif a.begins_with("--seed="):
			_seed = int(a.trim_prefix("--seed="))
	if _seed == 0:
		_seed = 10000 + randi() % 1000000 * 1000
	print("seed base %d" % _seed)
	_run.call_deferred()


func _step(name: String, ok: bool, detail: String = "") -> void:
	_steps.append({"step": name, "ok": ok, "detail": detail})
	if not ok:
		_failed += 1
	print("%s %s %s" % ["PASS" if ok else "FAIL", name, detail])


func _service(dir: String) -> NakamaService:
	var s := NakamaService.new()
	s.store_dir = dir
	root.add_child(s)
	s.setup(ServerProfile.custom(_url))
	return s


## A finished game played by the autopilot, handed over as the player's.
func _game(setup: GameSetup, ticks: int, seed_value: int) -> GameSession:
	setup.seed = seed_value
	setup.autopilot = true
	setup.bot_skill = BotProfile.Skill.NORMAL if setup.mode != MatchConfig.MODE_CLASSIC else -1
	var g := GameSession.new(setup)
	while g.sim.state.tick < ticks and not g.sim.state.ended:
		g.step_once()
	setup.autopilot = false
	g.save_replay()
	return g


func _verifier() -> Dictionary:
	var out := []
	var t0 := Time.get_ticks_msec()
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"-s", "src/server/verify_main.gd", "--", "--nakama-url=" + _url, "--once"], out, true)
	return {"code": code, "log": "".join(out), "ms": Time.get_ticks_msec() - t0}


func _run() -> void:
	var base := "user://p7_e2e_%d" % Time.get_unix_time_from_system()
	var a := _service(base + "/device_a")
	_step("sign in", await a.start() == NakamaService.State.ONLINE, a.state_name())
	_step("feature switches", a.config.feature("progression") and a.config.feature("friends") and a.config.feature("account_transfer"), str(a.config.features))
	var up := RunUploader.new(a)
	up.dir = base + "/outbox_a"
	var prog := ProgressService.new(a)

	# three real games and one forged replay
	var games := [
		_game(GameSetup.arena_large(Difficulty.NORMAL, 7), 1800, _seed + 1),
		_game(GameSetup.arena(Difficulty.NORMAL, 3), 5000, _seed + 2),
		_game(GameSetup.classic(Difficulty.NORMAL, 0), 3000, _seed + 3),
	]
	var ids := []
	for g in games:
		var id := up.enqueue(g)
		if id == "":
			print("  (game seed %d ended at tick %d: not eligible)" % [g.setup.seed, g.sim.state.tick])
		else:
			ids.append(id)
	_step("games queued", ids.size() >= 2, "%d of %d eligible" % [ids.size(), games.size()])
	await up.sync()
	_step("uploaded", up.entries.all(func(e: Dictionary) -> bool: return e.state == "pending"), str(up.entries.map(func(e: Dictionary) -> String: return e.state)))
	var forged := _forged_replay()
	var fid := RunUploader.new_run_id()
	var fr := await a.call_rpc("run_submit", {"run_id": fid, "mode": "arena", "sim_version": SimVersion.SIM_VERSION, "bot_skill": BotProfile.Skill.NORMAL,
			"claimed_score": 99999, "replay": Marshalls.raw_to_base64(forged)})
	_step("forged replay accepted for verification", fr.ok, str(fr.get("message", "")))

	var v := _verifier()
	_step("verifier worker ran", v.code == 0 and v.log.contains("verifier: done"), "%d ms" % v.ms)
	print(v.log.strip_edges().indent("    | "))

	await up.sync()
	var states := up.entries.map(func(e: Dictionary) -> String: return "%s:%s(+%d)" % [e.mode, e.state, e.xp])
	_step("games verified", up.recent().size() == ids.size() and up.recent().all(func(e: Dictionary) -> bool: return e.state == "verified"), str(states))
	var st := await a.call_rpc("run_status", {"run_ids": [fid]})
	var fst: Dictionary = st.data.runs[0] if st.ok else {}
	_step("forged replay rejected", fst.get("status") == "rejected" and fst.get("reason") == "bot_mismatch", str(fst))
	var xp := 0
	for e in up.recent():
		xp += int(e.xp)
	await prog.fetch()
	var p := prog.progress
	_step("XP and level from the verdicts", xp > 0 and int(p.get("xp", -1)) == xp, "xp %s level %s (sum of verdicts %d)" % [p.get("xp"), p.get("account_level"), xp])
	var played := 0
	for m in p.get("stats", {}):
		played += int(p.stats[m].matches_played)
	_step("stats per mode", played == ids.size(), str(p.get("stats", {}).keys()))
	var first: Array = p.get("achievements", []).filter(func(x: Dictionary) -> bool: return x.id == "first_run")
	_step("achievement unlocked", first.size() == 1 and first[0].unlocked_at != null, "")

	# move the account to a second device
	var b := _service(base + "/device_b")
	await b.start()
	var b_first := b.user_id
	var acc_a := AccountService.new(a)
	var code := await acc_a.create_code()
	_step("transfer code", code.ok, "%s, %d s" % [code.get("code", "").left(3) + "…", code.get("ttl_s", 0)])
	var acc_b := AccountService.new(b)
	var cl := await acc_b.claim(code.code)
	_step("second device claims the account", cl.ok and b.user_id == a.user_id and b_first != a.user_id, cl.message)
	var prog_b := ProgressService.new(b)
	await prog_b.fetch()
	_step("progress on the second device", int(prog_b.progress.get("xp", -1)) == xp, "xp %s" % prog_b.progress.get("xp"))
	var b_restart := _service(base + "/device_b")
	await b_restart.start()
	_step("second device after an app restart", b_restart.user_id == a.user_id, "")

	# friends
	var c := _service(base + "/device_c")
	await c.start()
	var sa := SocialService.new(a)
	var sc := SocialService.new(c)
	var acc := await c.call_rpc("profile_get")
	var r := await sa.add(str(acc.data.get("username", "")))
	await sc.fetch()
	_step("friend invite", r.ok and sc.friends.size() == 1 and int(sc.friends[0].state) == SocialService.State.RECEIVED, r.message)
	var aname := str((await a.call_rpc("profile_get")).data.get("username", ""))
	r = await sc.add(aname)
	var fp := await sc.profile(a.user_id)
	_step("friend accepted, profile visible", r.ok and fp.ok and int(fp.profile.account_level) >= 1, str(fp.get("profile", {}).get("account_level", fp.message)))

	# delete the friend's account
	var acc_c := AccountService.new(c)
	var old_c := c.user_id
	var del := await acc_c.delete_account()
	_step("account deleted, new empty account", del.ok and c.is_online() and c.user_id != old_c, del.message)
	await sa.fetch()
	_step("deleted account gone from friends", sa.friends.is_empty(), str(sa.friends.size()))

	print("\n%d steps, %d failed" % [_steps.size(), _failed])
	if _out != "":
		var f := FileAccess.open(_out, FileAccess.WRITE)
		f.store_string(JSON.stringify({"url": _url, "steps": _steps, "failed": _failed}, "  "))
	quit(1 if _failed > 0 else 0)


## A consistent replay with passive opponents (passes ReplayVerifier, fails the bot check).
func _forged_replay() -> PackedByteArray:
	var setup := GameSetup.arena(Difficulty.NORMAL, 3)
	setup.seed = _seed + 100
	setup.bot_skill = BotProfile.Skill.NORMAL
	var cfg := MatchConfig.new()
	cfg.sim_version = setup.sim_version
	cfg.mode = setup.mode
	cfg.ruleset = Difficulty.ruleset(setup.mode, setup.difficulty, setup.sim_version)
	cfg.seed = setup.seed
	cfg.player_count = 4
	cfg.ghost_count = setup.ghost_count
	var sim := LevelCatalog.new_simulation(cfg, setup.level_ref)
	var rep := Replay.new()
	rep.begin(sim, setup.level_ref)
	var me := GameSession.make_bot(setup, 0)
	while sim.state.tick < 1200 and not sim.state.ended:
		var f := InputFrame.new(4)
		f.set_dir(0, me.decide(sim, 0))
		rep.record(sim.state.tick, f)
		sim.step(f)
		rep.after_step(sim)
	rep.finish(sim)
	return rep.to_bytes()
