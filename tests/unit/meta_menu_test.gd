extends TestCase
## Phase 7 screens (src/ui/meta_menu.gd) built against the in-memory server:
## the profile links follow the server's switches; progress, friends and
## account screens show and act on the services.


func _service(fake: FakeOnlineBackend) -> NakamaService:
	var s := NakamaService.new()
	s.store_dir = "user://test_meta_menu_%d_%d" % [Time.get_ticks_usec(), randi()]
	s.client_version = "0.5.0"
	s.now_fn = fake.clock()
	s.setup(ServerProfile.dev(), fake)
	return s


func _free(nodes: Array) -> void:
	for n in nodes:
		if n is NakamaService:
			for f in DirAccess.get_files_at(n.store_dir):
				DirAccess.remove_absolute(n.store_dir + "/" + f)
			DirAccess.remove_absolute(n.store_dir)
		n.free()


func _labels(root: Node) -> String:
	var out := []
	for c in root.find_children("*", "Label", true, false):
		out.append(c.text)
	return "\n".join(out)


func test_profile_links_follow_switches() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	var s := _service(fake)
	await s.start()
	var links := {"progress": func() -> void: pass, "friends": func() -> void: pass, "account": func() -> void: pass}
	var root := VBoxContainer.new()
	var ui := OnlineMenu.build_profile(root, s, ProfileService.new(s), func() -> void: pass, links)
	check(not ui.has("progress") and not ui.has("friends") and not ui.has("account"), "old server: no Phase 7 buttons")
	fake.features.merge({"progression": true, "friends": true, "account_transfer": true})
	await s.restart_session()
	var root2 := VBoxContainer.new()
	ui = OnlineMenu.build_profile(root2, s, ProfileService.new(s), func() -> void: pass, links)
	check(ui.has("progress") and ui.has("friends") and ui.has("account"), "Phase 7 buttons with the switches on")
	_free([s, root, root2])
	finished = true


func test_progress_screen() -> void:
	var prog := ProgressService.new(null)
	var root := VBoxContainer.new()
	MetaMenu.build_progress(root, prog, null, func() -> void: pass)
	check(_labels(root).contains("Loading"), "loading before data")
	prog.progress = {"account_level": 3, "xp": 450, "level_xp": 300, "next_level_xp": 600, "xp_today": 450, "daily_cap": 1500,
			"pending_runs": 1, "stats": {"classic": {"matches_played": 2, "best_score": 12345, "highest_level": 5, "play_ticks": 108000},
			"arena": {"matches_played": 0}}, "achievements": [
				{"id": "first_run", "name_key": "ach_first_run", "description_key": "ach_first_run_desc", "target": 1, "progress": 1, "unlocked_at": "2026-12-05T10:00:00Z"},
				{"id": "runs_50", "name_key": "ach_runs_50", "description_key": "ach_runs_50_desc", "target": 50, "progress": 2, "unlocked_at": null}]}
	var root2 := VBoxContainer.new()
	var ui := MetaMenu.build_progress(root2, prog, null, func() -> void: pass)
	var text := _labels(root2)
	check_eq(ui.level.text, "Level 3", "level")
	check(text.contains("450 / 600 XP to level 4"), "xp line")
	check(text.contains("12 345") and text.contains("Highest level 5") and text.contains("1 h 0 min"), "classic stats")
	check(text.contains("No verified games yet"), "unplayed mode")
	check(text.contains("First Steps") and text.contains("(2 / 50)"), "achievements")
	check_eq(ui.achievements, 1, "one unlocked")
	check(ui.sync.text.contains("1 being verified"), "sync line: %s" % ui.sync.text)
	check(is_equal_approx(ProgressService.level_fraction(prog.progress), 0.5), "bar fraction")
	check_eq(MetaMenu.result_line({"mode": "large_arena", "state": "verified", "xp": 22}), "Large Arena  -  +22 XP", "result line")
	check(MetaMenu.result_line({"mode": "arena", "state": "rejected", "reason": "bot_mismatch"}).contains("not counted"), "rejected line")
	_free([root, root2])


func test_friends_screen_actions() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	fake.features["friends"] = true
	var a := _service(fake)
	var b := _service(fake)
	await a.start()
	await b.start()
	var sa := SocialService.new(a)
	var refreshes := [0]
	var root := VBoxContainer.new()
	var ui := MetaMenu.build_friends(root, sa, "u-" + a.user_id, func() -> void: pass, func(_v: Dictionary) -> void: refreshes[0] += 1)
	check_eq(ui.my_code.text, "u-" + a.user_id, "own code shown")
	check(_labels(root).contains("No friends yet"), "empty list")
	ui.edit.text = "nobody"
	ui.add.pressed.emit()
	check(ui.message.text.contains("No player"), "unknown code message")
	ui.edit.text = "u-" + b.user_id
	ui.add.pressed.emit()
	check_eq(refreshes[0], 1, "screen refreshed after the invite")
	var root2 := VBoxContainer.new()
	ui = MetaMenu.build_friends(root2, sa, "x", func() -> void: pass, func(_v: Dictionary) -> void: pass)
	check_eq(ui.groups[SocialService.State.SENT].size(), 1, "listed as waiting")
	var viewing := {"display_name": "Maze Fox", "account_level": 4, "achievements_unlocked": 2, "achievements_total": 8,
			"stats": {"arena": {"matches_played": 3, "best_score": 900, "wins": 1}}}
	var root3 := VBoxContainer.new()
	MetaMenu.build_friends(root3, sa, "x", func() -> void: pass, func(_v: Dictionary) -> void: pass, viewing)
	check(_labels(root3).contains("Level 4  -  2 / 8 achievements") and _labels(root3).contains("3 games, best 900, 1 wins"), "friend profile shown")
	_free([a, b, root, root2, root3])
	finished = true


func test_account_screen_code_and_delete_confirmation() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	fake.features["account_transfer"] = true
	var s := _service(fake)
	await s.start()
	var acc := AccountService.new(s)
	var root := VBoxContainer.new()
	var ui := MetaMenu.build_account(root, acc, func() -> void: pass, func(_c: bool) -> void: pass)
	ui.get_code.pressed.emit()
	check(ui.code.text.length() == 11 and ui.message.text.contains("10 minutes"), "code shown: %s" % ui.code.text)
	ui.claim_edit.text = "ZZZZZ-ZZZZZ"
	ui.claim.pressed.emit()
	check(ui.message.text.contains("not valid"), "bad code message: %s" % ui.message.text)
	var root2 := VBoxContainer.new()
	var deleted := [false]
	ui = MetaMenu.build_account(root2, acc, func() -> void: pass, func(_c: bool) -> void: deleted[0] = true, true)
	check(ui.delete.disabled, "delete disabled until DELETE is typed")
	ui.confirm_edit.text = "delete"
	ui.confirm_edit.text_changed.emit("delete")
	check(ui.delete.disabled, "lower case does not confirm")
	ui.confirm_edit.text_changed.emit("DELETE")
	check(not ui.delete.disabled, "enabled after DELETE")
	var uid := s.user_id
	ui.delete.pressed.emit()
	check(deleted[0] and s.user_id != uid, "account deleted, new account")
	_free([s, root, root2])
	finished = true
