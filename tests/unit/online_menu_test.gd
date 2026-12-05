extends TestCase
## Phase 5.7: the online profile screen and status line, built against the
## in-memory server. Google linking stays disabled (D4).


func _service(fake: FakeOnlineBackend) -> NakamaService:
	var s := NakamaService.new()
	s.store_dir = "user://test_online_menu_%d_%d" % [Time.get_ticks_usec(), randi()]
	s.client_version = "0.5.0"
	s.now_fn = fake.clock()
	s.setup(ServerProfile.dev(), fake)
	return s


func _cleanup(s: NakamaService, root: Control) -> void:
	for f in DirAccess.get_files_at(s.store_dir):
		DirAccess.remove_absolute(s.store_dir + "/" + f)
	DirAccess.remove_absolute(s.store_dir)
	s.free()
	root.free()


func test_profile_screen_online() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	fake.latest_version = "99.0.0"  # newer than any build (the hint compares with the project version)
	var s := _service(fake)
	await s.start()
	var p := ProfileService.new(s)
	await p.update({"display_name": "Maze Fox"})
	check_eq(OnlineMenu.status_text(s, p), "Online as Maze Fox", "status line")
	var root := VBoxContainer.new()
	var ui := OnlineMenu.build_profile(root, s, p, func() -> void: pass)
	check(ui.has("name") and ui.name.text == "Maze Fox", "name field filled")
	check(ui.google.disabled and ui.google.text.contains("not available"), "Google button disabled (D4)")
	ui.name.text = "x"
	ui.save.pressed.emit()
	check(ui.message.text.contains("3 to 20"), "local refusal shown: %s" % ui.message.text)
	ui.name.text = "Ghost Runner"
	ui.save.pressed.emit()
	check_eq(ui.message.text, "Saved", "saved")
	check_eq(fake.profiles[s.user_id].display_name, "Ghost Runner", "sent to the server")
	check(root.get_children().any(func(c: Node) -> bool: return c is Label and c.text.contains("99.0.0")), "update hint shown (latest 99.0.0)")
	_cleanup(s, root)
	finished = true


func test_profile_screen_update_required() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	fake.min_version = "0.6.0"
	var s := _service(fake)
	await s.start()
	var root := VBoxContainer.new()
	var ui := OnlineMenu.build_profile(root, s, ProfileService.new(s), func() -> void: pass)
	check(not ui.has("name"), "no editing")
	check(ui.message.text.contains("too old") and ui.message.text.contains("offline modes still work"), "update message")
	check_eq(OnlineMenu.status_text(s, null), "Update required to play online", "status line")
	_cleanup(s, root)
	finished = true


func test_profile_screen_unavailable() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	fake.reachable = false
	var s := _service(fake)
	await s.start()
	var root := VBoxContainer.new()
	var ui := OnlineMenu.build_profile(root, s, ProfileService.new(s), func() -> void: pass)
	check(ui.message.text.contains("127.0.0.1:7350"), "shows the server")
	check(root.get_children().any(func(c: Node) -> bool: return c is Button and c.text == "Retry"), "retry button")
	check_eq(OnlineMenu.status_text(s, null), "Online: server unavailable", "status line")
	_cleanup(s, root)
	finished = true


func test_google_needs_flag_and_client_id() -> void:
	var s := NakamaService.new()
	s.config = RemoteConfig.from_json('{"min_client_version":"0.5.0","features":{"google_link":true}}')
	check(not OnlineMenu.google_link_available(s), "flag alone is not enough: no client ID in this build")
	s.free()
