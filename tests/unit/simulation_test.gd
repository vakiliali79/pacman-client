extends TestCase


func _sim(players: int, seed: int = 7, mode: int = MatchConfig.MODE_ARENA_FFA) -> Simulation:
	var cfg := MatchConfig.new()
	cfg.mode = mode
	cfg.seed = seed
	cfg.player_count = players
	cfg.ghost_count = 4
	return Simulation.new(cfg, TestMazes.arena_8p())


func _run(sim: Simulation, ticks: int, seed: int) -> void:
	var ctrls: Array[Controller] = []
	for i in sim.config.player_count:
		ctrls.append(ScriptedController.new(seed * 31 + i))
	for t in ticks:
		var f := InputFrame.new(sim.config.player_count)
		for i in ctrls.size():
			f.set_dir(i, ctrls[i].decide(sim, i))
		sim.step(f)


func test_test_maze_is_connected() -> void:
	var lvl := TestMazes.arena_8p()
	var goal := PackedByteArray()
	goal.resize(lvl.width * lvl.height)
	var blocked := goal.duplicate()
	for i in goal.size():
		if lvl.items[i] == LevelData.ITEM_NONE:
			continue
		goal.fill(0)
		goal[i] = 1
		check(i == lvl.pac_spawns[0] or GridBfs.first_step_to(lvl, lvl.pac_spawns[0], goal, blocked) != Dir.NONE,
			"item tile %d unreachable" % i)
	for s in lvl.pac_spawns:
		check_eq(lvl.pac_reachable[s], 1, "spawn %d reachable" % s)
	for g in lvl.ghost_spawns:
		check_eq(lvl.pac_reachable[g], 0, "ghost house interior must be closed to pacs")
		check(lvl.dist_to_exit[g] < LevelData.FAR, "ghost spawn %d can leave the house" % g)
	check_eq(lvl.pac_spawns.size(), 8)


func test_pellet_scoring() -> void:
	var sim := _sim(1)
	var p := sim.state.pacs[0]
	var f := InputFrame.new(1)
	f.set_dir(0, Dir.RIGHT)
	var events: Array[SimEvent] = []
	for i in 12:
		events.append_array(sim.step(f))
		f = InputFrame.new(1)
	var pellets := events.filter(func(e: SimEvent) -> bool: return e.type == SimEvent.Type.PELLET_EATEN)
	check(pellets.size() >= 2, "should eat pellets moving right from spawn")
	check_eq(p.score, pellets.size() * 10)


func test_items_never_increase_and_scores_consistent() -> void:
	var sim := _sim(8, 3)
	var last := sim.state.items_left
	for t in 1500:
		var f := InputFrame.new(8)
		sim.step(f)
		check(sim.state.items_left <= last, "items increased")
		last = sim.state.items_left
	_run(sim, 1500, 3)
	for p in sim.state.pacs:
		check(p.score >= 0)
		check(sim.level.is_open(p.tx, p.ty), "pac %d inside wall" % p.id)
	for g in sim.state.ghosts:
		check(sim.level.is_ghost_open(g.tx, g.ty), "ghost %d inside wall" % g.id)


func test_serialize_roundtrip_is_exact() -> void:
	var sim := _sim(8, 11)
	_run(sim, 400, 11)
	var bytes := sim.state.serialize()
	var copy := SimState.deserialize(bytes)
	check_eq(copy.serialize(), bytes)
	check_eq(copy.hash_hex(), sim.state.hash_hex())


func test_snapshot_restore_continues_identically() -> void:
	var a := _sim(8, 5)
	var b := _sim(8, 5)
	_run(a, 300, 5)
	_run(b, 300, 5)
	var snap := a.state.serialize()
	# continue a normally; b from a restored snapshot with the same inputs
	b.restore(snap)
	var ra := ScriptedController.new(77)
	var rb := ScriptedController.new(77)
	for t in 600:
		var fa := InputFrame.new(8)
		var fb := InputFrame.new(8)
		fa.set_dir(t % 8, ra.decide(a, 0))
		fb.set_dir(t % 8, rb.decide(b, 0))
		a.step(fa)
		b.step(fb)
	check_eq(b.state.hash_hex(), a.state.hash_hex())


func test_classic_mode_ends_when_out_of_lives() -> void:
	var sim := _sim(1, 1, MatchConfig.MODE_CLASSIC)
	var guard := 0
	while not sim.state.ended and guard < 30 * 600:
		sim.step(InputFrame.new(1))   # idle pac: ghosts will catch it
		guard += 1
	check(sim.state.ended, "classic should end")
	check_eq(sim.state.end_reason, GameMode.END_LIVES)
	check_eq(sim.state.pacs[0].deaths, 3)


func test_bot_clears_pellets_over_time() -> void:
	var sim := _sim(4, 9)
	var bots: Array[Controller] = [SimpleBot.new(), SimpleBot.new(), SimpleBot.new(), SimpleBot.new()]
	var start := sim.state.items_left
	for t in 1800:
		var f := InputFrame.new(4)
		for i in 4:
			f.set_dir(i, bots[i].decide(sim, i))
		sim.step(f)
	check(sim.state.items_left < start / 2, "bots should eat most pellets in 60 s (left %d of %d)" % [sim.state.items_left, start])
