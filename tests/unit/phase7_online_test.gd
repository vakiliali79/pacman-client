extends TestCase
## Phase 7 client services against the in-memory server
## (tests/fixtures/fake_online_backend.gd): the run outbox (offline queue,
## upload, verdicts, duplicates, refusals, back-off, restart, cap), account
## transfer and deletion, and friends.

var _dirs: Array[String] = []


func _dir() -> String:
	var d := "user://test_p7_%d_%d" % [Time.get_ticks_usec(), randi()]
	_dirs.append(d)
	return d


func _service(fake: FakeOnlineBackend, dir: String = "") -> NakamaService:
	var s := NakamaService.new()
	s.store_dir = dir if dir != "" else _dir()
	s.client_version = "0.5.0"
	s.now_fn = fake.clock()
	s.setup(ServerProfile.dev(), fake)
	return s


func _uploader(s: NakamaService, fake: FakeOnlineBackend, dir: String = "") -> RunUploader:
	var u := RunUploader.new(s)
	u.dir = dir if dir != "" else _dir()
	u.now_fn = fake.clock()
	return u


func _cleanup(nodes: Array) -> void:
	for n in nodes:
		n.free()
	for d in _dirs:
		if DirAccess.dir_exists_absolute(d):
			for f in DirAccess.get_files_at(d):
				DirAccess.remove_absolute(d + "/" + f)
			DirAccess.remove_absolute(d)
	_dirs.clear()


## A finished game the player played (played here by the autopilot, then
## marked as the player's, as a real game would be).
static var _seed := 100
func _game(ticks := 950) -> GameSession:
	var setup := GameSetup.arena_large(Difficulty.NORMAL, 1)   # timed: never ends early
	_seed += 1
	setup.seed = _seed
	setup.autopilot = true
	var s := GameSession.new(setup)
	while s.sim.state.tick < ticks and not s.sim.state.ended:
		s.step_once()
	setup.autopilot = false
	s.save_replay()
	return s


func test_outbox_queues_offline_and_uploads_when_online() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	var s := _service(fake)
	var u := _uploader(s, fake)
	var short := _game(300)
	check(not RunUploader.eligible(short), "a game under 30 s does not count")
	var auto := _game()
	auto.setup.autopilot = true
	check(not RunUploader.eligible(auto), "autopilot games do not count")
	var g := _game()
	var id := u.enqueue(g)
	check(id.length() == 36 and id[14] == "4", "uuid v4 run id")
	check_eq(u.queued_count(), 1, "queued while offline")
	check(FileAccess.file_exists(u._file(id)), "replay copied into the outbox")
	check(not await u.sync(), "nothing sent while offline")
	await s.start()
	check(not await u.sync(), "server without the progression switch: nothing sent")
	check_eq(fake.count("rpc:run_submit"), 0, "no submit")
	fake.features["progression"] = true
	await s.restart_session()
	var changes := [0]
	u.changed.connect(func() -> void: changes[0] += 1)
	check(await u.sync(), "sent")
	check_eq(fake.count("rpc:run_submit"), 1, "one submit")
	check_eq(u.entries[0].state, "pending", "pending verdict")
	check(not FileAccess.file_exists(u._file(id)), "local copy dropped once the server has it")
	check_eq(fake.runs[id].mode, "large_arena", "mode sent")
	fake.verdicts[id] = {"status": "verified", "xp": 75}
	await u.sync()
	check_eq(u.entries[0].state, "verified", "verdict read")
	check_eq(u.entries[0].xp, 75, "xp read")
	check_eq(u.recent().size(), 1, "shown in recent results")
	check(changes[0] >= 2, "changed emitted")
	check_eq(u.pending_count(), 0, "nothing waiting")
	_cleanup([s])
	finished = true


func test_outbox_refusals_backoff_and_restart() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	fake.features["progression"] = true
	var s := _service(fake)
	await s.start()
	var dir := _dir()
	var u := _uploader(s, fake, dir)
	var g := _game()
	var a := u.enqueue(g)
	var b := u.enqueue(g)   # the same replay twice: the second is a duplicate
	await u.sync()
	check_eq(u._entry(a).state, "pending", "first accepted")
	check_eq(u._entry(b).state, "duplicate", "same replay refused as duplicate")
	# server unreachable: stays queued with a back-off
	var c := u.enqueue(_game())
	fake.reachable = false
	await u.sync()
	check_eq(u._entry(c).state, "queued", "kept while unreachable")
	check(int(u._entry(c).next_try) > fake.now, "back-off set")
	fake.reachable = true
	s._set_state(NakamaService.State.ONLINE)
	await u.sync()
	check_eq(u._entry(c).state, "queued", "waits for the back-off")
	fake.now += 700
	await u.sync()
	check_eq(u._entry(c).state, "pending", "sent after the back-off")
	# rate limited: kept, later
	var d := u.enqueue(_game())
	fake.rate_limited = true
	await u.sync()
	check_eq(u._entry(d).state, "queued", "rate limited: kept")
	# restart: a new uploader on the same outbox sees the same entries
	var u2 := _uploader(s, fake, dir)
	check_eq(u2.queued_count(), 1, "queue survives a restart")
	check_eq(u2.pending_count(), 3, "pending entries survive a restart")
	fake.rate_limited = false
	fake.now += 400
	await u2.sync()
	check_eq(u2._entry(d).state, "pending", "sent after the restart")
	# the server forgot a run: it is sent again (the replay is gone, so invalid)
	fake.runs.erase(a)
	await u2.sync()   # status "unknown": queued again
	await u2.sync()   # resend: the local copy was dropped after the first upload
	check_eq(u2._entry(a).state, "invalid", "a run the server lost and that has no replay left is dropped")
	_cleanup([s])
	finished = true


func test_outbox_cap() -> void:
	var fake := FakeOnlineBackend.new()
	var s := _service(fake)
	var u := _uploader(s, fake)
	var g := _game()
	var first := u.enqueue(g)
	for i in RunUploader.MAX_QUEUED + 1:
		u.enqueue(g)
	check_eq(u.queued_count(), RunUploader.MAX_QUEUED, "at most MAX_QUEUED wait")
	check(u._entry(first).is_empty() and not FileAccess.file_exists(u._file(first)), "oldest dropped with its file")
	u.clear()
	check_eq(u.entries.size(), 0, "clear empties the outbox")
	_cleanup([s])


func test_account_transfer_and_delete() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	fake.features["account_transfer"] = true
	var old := _service(fake)
	await old.start()
	var target := old.user_id
	var acc_old := AccountService.new(old)
	var code := await acc_old.create_code()
	check(code.ok and code.code.length() == 11, "code created")
	var fresh := _service(fake)
	await fresh.start()
	check(fresh.user_id != target, "new device starts on its own account")
	var u := _uploader(fresh, fake)
	var acc_new := AccountService.new(fresh, u)
	var bad := await acc_new.claim("ZZZZZ-ZZZZZ")
	check(not bad.ok and bad.message.contains("not valid"), "wrong code: %s" % bad.message)
	check(not (await acc_new.claim("abc")).ok, "malformed code refused locally")
	var r := await acc_new.claim(code.code.to_lower())
	check(r.ok, "claimed: %s" % r.message)
	check_eq(fresh.user_id, target, "the new device is on the old account")
	# delete the account from the new device
	u.enqueue(_game())
	var device_before := fresh._device_id()
	var del := await acc_new.delete_account()
	check(del.ok, "deleted")
	check_eq(u.entries.size(), 0, "outbox cleared")
	check(fresh._device_id() != device_before, "new device id after deletion")
	check(fresh.is_online() and fresh.user_id != target, "signed in to a new empty account")
	_cleanup([old, fresh])
	finished = true


func test_friends() -> void:
	finished = false
	var fake := FakeOnlineBackend.new()
	fake.features["friends"] = true
	var a := _service(fake)
	var b := _service(fake)
	await a.start()
	await b.start()
	var sa := SocialService.new(a)
	var sb := SocialService.new(b)
	check(not (await sa.add("")).ok, "empty code refused locally")
	var miss := await sa.add("nobody")
	check(not miss.ok and miss.message.contains("No player"), "unknown code: %s" % miss.message)
	check((await sa.add("u-" + b.user_id)).ok, "invite sent")
	check_eq(sa.friends[0].state, SocialService.State.SENT, "listed as sent")
	await sb.fetch()
	check_eq(sb.friends[0].state, SocialService.State.RECEIVED, "listed as received")
	check((await sb.add("u-" + a.user_id)).ok, "accepted")
	check_eq(sb.friends[0].state, SocialService.State.FRIEND, "friends")
	check((await sa.remove(b.user_id)).ok, "removed")
	check_eq(sa.friends.size(), 0, "gone")
	_cleanup([a, b])
	finished = true
