extends SceneTree
## Phase 7 desktop run of the real main menu against a running stack, with
## the real verifier worker: plays two games as the player, syncs them,
## verifies them, then captures the profile, progress (top and bottom),
## friends (an invite from a second account, then accepted, then a friend's
## profile) and account screens (transfer code, delete confirmation, not
## confirmed). Needs a display and the server key for the verifier:
##
##   ARENA_HTTP_KEY=... xvfb-run -a -s "-screen 0 720x1280x24" godot --rendering-driver opengl3 \
##       --resolution 720x1280 -s tools/phase7/ui_capture.gd -- --out=results/phase7/captures

var _out := "results/phase7/captures"
var _url := "http://127.0.0.1:7350"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(file: String) -> void:
	await _frames(10)
	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(_out)
	img.save_png("%s/%s" % [_out, file])
	print("SHOT %s/%s" % [_out, file])


func _find(n: Node, pred: Callable) -> Node:
	if pred.call(n):
		return n
	for c in n.get_children():
		var f := _find(c, pred)
		if f:
			return f
	return null


func _button(menu: Node, text: String) -> Button:
	return _find(menu, func(n: Node) -> bool: return n is Button and n.text == text)


func _scroll(menu: Node, to: int) -> void:
	var scroll: ScrollContainer = _find(menu, func(n: Node) -> bool: return n is ScrollContainer)
	if scroll:
		await _frames(2)
		scroll.scroll_vertical = to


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


func _wait(cond: Callable, ms: int = 15000) -> void:
	var t0 := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t0 < ms:
		await _frames(5)


func _run() -> void:
	change_scene_to_file("res://scenes/main_menu.tscn")
	await _frames(5)
	var menu := current_scene
	var s := Online.service(self)
	await _wait(func() -> bool: return s.is_online() and not Online.profile(self).profile.is_empty())
	print("STATE %s %s" % [s.state_name(), s.last_error])
	var prof := Online.profile(self)
	if str(prof.profile.get("display_name", "")) == "":
		await prof.update({"display_name": "Maze Fox"})

	# two games played as the player, synced and verified
	var runs := Online.runs(self)
	var t := int(Time.get_unix_time_from_system()) % 100000
	runs.enqueue(_game(GameSetup.classic(Difficulty.NORMAL, 0), 4000, 9000 + t))
	runs.enqueue(_game(GameSetup.arena_large(Difficulty.NORMAL, 7), 2400, 9100 + t))
	await runs.sync()
	var out := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"-s", "src/server/verify_main.gd", "--", "--nakama-url=" + _url, "--once"], out, true)
	print("VERIFIER %d\n%s" % [code, "".join(out).strip_edges()])
	await runs.sync()
	runs.enqueue(_game(GameSetup.arena_large(Difficulty.HARD, 7), 1000, 9200 + t))   # left waiting, as offline

	menu._show_online()
	await _shot("1_profile.png")
	menu._show_progress()
	await _wait(func() -> bool: return not Online.progress(self).progress.is_empty())
	await _frames(20)
	await _shot("2_progress_top.png")
	await _scroll(menu, 1100)
	await _shot("3_progress_achievements.png")
	await _scroll(menu, 10000)
	await _shot("4_progress_bottom.png")

	# a second account sends a friend invite
	var b := NakamaService.new()
	b.store_dir = "user://p7_capture_friend_%d" % t
	root.add_child(b)
	b.setup(ServerProfile.custom(_url))
	await b.start()
	await ProfileService.new(b).update({"display_name": "Neon Kite"})
	var sb := SocialService.new(b)
	await sb.add(str(prof.profile.get("username", "")))
	menu._show_friends()
	await _wait(func() -> bool: return not Online.social(self).friends.is_empty())
	await _frames(20)
	await _shot("5_friends_invite.png")
	var accept := _button(menu, "Accept")
	if accept:
		accept.pressed.emit()
		await _wait(func() -> bool: return _button(menu, "View") != null, 5000)
	await _shot("6_friends_list.png")
	var view := _button(menu, "View")
	if view:
		view.pressed.emit()
		await _wait(func() -> bool: return _button(menu, "Close") != null, 5000)
	await _scroll(menu, 0)
	await _shot("7_friend_profile.png")

	menu._show_account(false)
	await _frames(5)
	var get_code := _button(menu, "Get a transfer code")
	if get_code:
		get_code.pressed.emit()
		await _wait(func() -> bool:
			var l: Label = _find(menu, func(n: Node) -> bool: return n is Label and n.text.length() == 11 and n.text[5] == "-")
			return l != null, 5000)
	await _shot("8_account_code.png")
	menu._show_account(true)
	await _shot("9_account_delete_confirm.png")
	# clean up the helper account's friendship (the capture account keeps its data)
	await sb.remove(s.user_id)
	quit(0)
