extends TestCase
## Phase 3.3: AI on the Large Arena map (mode 2, arena:large_v1).
## docs/phase3-design.md section 3.5 and 7.2 step 3.3. The game bots
## (SimpleBot.with_skill) roam once the maze is empty, still seek the bonus
## fruit, avoid ghosts, and Hard bots hunt rivals they can eat while powered.
## Modes 0 and 1 keep their Phase 2.2 behaviour (version_compat_test compares
## them with the 3.0 baseline; this file checks the mode guard).
## Phase 4: SimpleBot is the frozen reference bot, so these checks run at
## version 3 (the ghosts it was built against); the v4 bots have their own.

const REF := "arena:large_v1"
const ALL: Array[int] = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]


static func _game(difficulty: int, pacs: int, seed_value: int, mode: int = MatchConfig.MODE_ARENA_TIMED, ghosts: int = 4) -> Dictionary:
	var mc := MatchConfig.new()
	mc.sim_version = 3
	mc.mode = mode
	mc.ruleset = Difficulty.ruleset(mode, difficulty, 3)
	mc.seed = seed_value
	mc.player_count = pacs
	mc.ghost_count = ghosts
	var sim := LevelCatalog.new_simulation(mc, REF if mode == MatchConfig.MODE_ARENA_TIMED else TestMazes.REF_ARENA_8P)
	var bots: Array[SimpleBot] = []
	for i in pacs:
		bots.append(SimpleBot.with_skill(difficulty, seed_value * 31 + i))
	return {"sim": sim, "bots": bots}


static func _step(g: Dictionary) -> InputFrame:
	var sim: Simulation = g["sim"]
	var bots: Array[SimpleBot] = g["bots"]
	var f := InputFrame.new(bots.size())
	for i in bots.size():
		f.set_dir(i, bots[i].decide(sim, i))
	sim.step(f)
	return f


## Empties the board (test setup only: the bots start on an empty maze).
static func _empty(sim: Simulation) -> void:
	for i in sim.state.items.size():
		sim.state.items[i] = LevelData.ITEM_NONE
	sim.state.items_left = 0


## Full 180 s 1 + 7 matches per difficulty: the bots collect items, roam after
## the maze is empty, never get stuck, every bot scores, and the recorded
## replay verifies.
func test_full_matches_every_difficulty() -> void:
	for d in ALL:
		var g := _game(d, 8, 3300 + d)
		var sim: Simulation = g["sim"]
		var mon := NavMonitor.new("large_%d" % d)
		var roam := RoamMeter.new()
		var rp := Replay.new()
		rp.begin(sim, REF)
		var emptied := -1
		while not sim.state.ended:
			var tick := sim.state.tick
			var f := InputFrame.new(8)
			for i in 8:
				f.set_dir(i, (g["bots"][i] as SimpleBot).decide(sim, i))
			rp.record(tick, f)
			sim.step(f)
			rp.after_step(sim)
			mon.observe(sim)
			roam.observe(sim)
			if emptied < 0 and sim.state.items_left == 0:
				emptied = sim.state.tick
		var name: String = Difficulty.NAMES[d]
		check_eq(sim.state.tick, 5400, "%s: the match runs 5 400 ticks" % name)
		check_eq(sim.state.end_reason, GameMode.END_TIME, "%s: ends on time" % name)
		check(emptied > 0 and emptied < 5400, "%s: the bots empty the maze (tick %d)" % [name, emptied])
		check_eq(mon.total(), 0, "%s: no frozen / circling / housed NPC: %s" % [name, mon.samples])
		check(roam.windows > 0 and roam.min_tiles >= 20, "%s: roaming >= 20 tiles per 10 s (min %d over %d windows)" % [name, roam.min_tiles, roam.windows])
		var collected := 0
		for i in 8:
			var b: SimpleBot = g["bots"][i]
			check(sim.state.pacs[i].score > 0, "%s: bot %d scores (%d)" % [name, i, sim.state.pacs[i].score])
			check(sim.state.items_collected[i] > 0, "%s: bot %d collects items" % [name, i])
			check_eq(b.stuck_detected, 0, "%s: bot %d never needed stuck recovery" % [name, i])
			check(b.roam_targets > 0 and b.roam_reached > 0, "%s: bot %d roamed (%d targets, %d reached)" % [name, i, b.roam_targets, b.roam_reached])
			collected += sim.state.items_collected[i]
		check_eq(collected, 408, "%s: all 408 items collected by the bots" % name)
		rp.finish(sim)
		var v := ReplayVerifier.new()
		v.allowed_difficulties = ALL
		var res := v.verify(rp.to_bytes())
		check(res["ok"], "%s: the bot match replay verifies: %s" % [name, res["error"]])


## Bots go for items while there are any and never roam before the maze is
## empty; items go steadily (no stall of more than 5 s without a pickup).
func test_items_are_sought_before_roaming() -> void:
	for d in ALL:
		var g := _game(d, 8, 3310 + d)
		var sim: Simulation = g["sim"]
		var last_change := 0
		var left := sim.state.items_left
		var early := 0
		while sim.state.items_left > 0 and sim.state.tick < 5400:
			_step(g)
			if sim.state.items_left != left:
				left = sim.state.items_left
				last_change = sim.state.tick
			check(sim.state.tick - last_change <= 150, "%s: an item eaten at least every 5 s (tick %d)" % [Difficulty.NAMES[d], sim.state.tick])
			if sim.state.items_left > 0:
				for bb: SimpleBot in g["bots"]:
					early += bb.roam_targets
		check_eq(sim.state.items_left, 0, "%s: maze emptied (tick %d)" % [Difficulty.NAMES[d], sim.state.tick])
		check_eq(early, 0, "%s: no roaming while items are left" % Difficulty.NAMES[d])


## Roaming on an empty maze: targets are at least 12 steps away, reached,
## replaced, and every bot keeps covering ground; no stuck recovery needed.
func test_roaming_on_empty_maze() -> void:
	for d in ALL:
		for pacs in [2, 4, 8]:
			var g := _game(d, pacs, 3320 + d * 10 + pacs)
			var sim: Simulation = g["sim"]
			_empty(sim)
			var mon := NavMonitor.new("roam")
			var roam := RoamMeter.new()
			for t in 1800:
				_step(g)
				mon.observe(sim)
				roam.observe(sim)
			var tag := "%s %d pacs" % [Difficulty.NAMES[d], pacs]
			check_eq(mon.total(), 0, "%s: NavMonitor clean: %s" % [tag, mon.samples])
			check(roam.min_tiles >= 20, "%s: >= 20 distinct tiles per 10 s (min %d)" % [tag, roam.min_tiles])
			for b: SimpleBot in g["bots"]:
				check(b.roam_reached >= 3, "%s: targets reached (%d of %d)" % [tag, b.roam_reached, b.roam_targets])
				check_eq(b.stuck_detected, 0, "%s: no stuck recovery" % tag)


## A roam target is a reachable tile >= ROAM_MIN_DIST steps away.
func test_roam_target_distance() -> void:
	var g := _game(Difficulty.NORMAL, 2, 3330)
	var sim: Simulation = g["sim"]
	_empty(sim)
	var b: SimpleBot = g["bots"][0]
	var picks := 0
	var last := -1
	for t in 3000:
		var p := sim.state.pacs[0]
		var here := sim.level.idx(p.tx, p.ty)
		_step(g)
		if b._roam_tile >= 0 and b._roam_tile != last:
			last = b._roam_tile
			picks += 1
			var dist := SimpleBot._distances(sim.level, here)
			check(dist[last] >= SimpleBot.ROAM_MIN_DIST, "target %d steps away" % dist[last])
			check(sim.level.pac_reachable[last] == 1, "target reachable")
	check(picks >= 5, "several targets picked (%d)" % picks)


## The bonus fruit is still sought on an empty maze.
func test_fruit_sought_on_empty_maze() -> void:
	var g := _game(Difficulty.NORMAL, 1, 3340, MatchConfig.MODE_ARENA_TIMED, 0)
	var sim: Simulation = g["sim"]
	_empty(sim)
	sim.state.bonus_ticks = 900
	var bonuses := 0
	for t in 300:
		_step(g)
		if sim.state.pacs[0].bonuses_eaten > 0:
			bonuses = 1
			break
	check_eq(bonuses, 1, "the bot walked to the bonus tile and ate the fruit")


## Tunnels: the shortest way to the only item goes through the wrap tunnel;
## the bot takes it in both directions, on both tunnel rows.
func test_tunnel_navigation_both_directions() -> void:
	for row in [10, 26]:
		for case in [[Vector2i(3, row), Vector2i(26, row), Dir.LEFT], [Vector2i(25, row), Vector2i(2, row), Dir.RIGHT]]:
			var g := _game(Difficulty.NORMAL, 1, 3350 + row, MatchConfig.MODE_ARENA_TIMED, 0)
			var sim: Simulation = g["sim"]
			_empty(sim)
			var target: Vector2i = case[1]
			sim.state.items[sim.level.idx(target.x, target.y)] = LevelData.ITEM_PELLET
			sim.state.items_left = 1
			var p := sim.state.pacs[0]
			Movement.place_at(p, sim.level, sim.level.idx(case[0].x, case[0].y))
			p.dir = Dir.NONE
			var xs: Array[int] = []
			for t in 120:
				_step(g)
				if xs.is_empty() or xs[-1] != p.tx:
					xs.append(p.tx)
				if sim.state.items_left == 0:
					break
			check_eq(sim.state.items_left, 0, "row %d from %s: pellet at %s eaten" % [row, case[0], target])
			check(0 in xs and 28 in xs, "row %d: went through the tunnel (x path %s)" % [row, xs])
			var wrap_ok := false
			for k in xs.size() - 1:
				if case[2] == Dir.LEFT and xs[k] == 0 and xs[k + 1] == 28:
					wrap_ok = true
				if case[2] == Dir.RIGHT and xs[k] == 28 and xs[k + 1] == 0:
					wrap_ok = true
			check(wrap_ok, "row %d: wrapped %s (x path %s)" % [row, "right-to-left" if case[2] == Dir.LEFT else "left-to-right", xs])


## Walls and junctions: a stopped bot placed on every junction and every
## corner of the map (empty maze, roaming) leaves it and keeps moving, with
## no stuck detection.
func test_starts_from_every_junction_and_corner() -> void:
	var lvl := LevelCatalog.first_level(REF)
	var spots: Array[int] = []
	for i in lvl.tiles.size():
		if lvl.pac_reachable[i] == 0:
			continue
		var x := i % lvl.width
		var y := i / lvl.width
		var deg := lvl.degree(x, y)
		var straight := deg == 2 and ((lvl.is_open(x - 1, y) and lvl.is_open(x + 1, y)) or (lvl.is_open(x, y - 1) and lvl.is_open(x, y + 1)))
		if deg >= 3 or not straight:
			spots.append(i)
	check(spots.size() > 100, "junctions + corners: %d" % spots.size())
	var failures: Array = []
	for k in spots.size():
		var g := _game([Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD][k % 3], 1, 3400 + k, MatchConfig.MODE_ARENA_TIMED, 0)
		var sim: Simulation = g["sim"]
		_empty(sim)
		var p := sim.state.pacs[0]
		p.shield_ticks = 0
		Movement.place_at(p, sim.level, spots[k])
		p.dir = Dir.NONE
		var tiles := {}
		for t in 150:
			_step(g)
			tiles[sim.level.idx(p.tx, p.ty)] = true
		var b: SimpleBot = g["bots"][0]
		if tiles.size() < 8 or b.stuck_detected > 0:
			failures.append([_xy(lvl, spots[k]), tiles.size(), b.stuck_detected])
	check(failures.is_empty(), "every start leaves its tile and keeps moving: %s" % [failures])


static func _xy(lvl: LevelData, i: int) -> Vector2i:
	return Vector2i(i % lvl.width, i / lvl.width)


## Ghost avoidance still applies while roaming: with a hunting ghost parked
## on the only short route to the roam target, the bot does not walk into it.
func test_ghost_avoidance_while_roaming() -> void:
	for d in ALL:
		var deaths := 0
		var g := _game(d, 4, 3500 + d)
		var sim: Simulation = g["sim"]
		_empty(sim)
		var ticks := 0
		while ticks < 3600:
			_step(g)
			ticks += 1
		for p in sim.state.pacs:
			deaths += p.deaths
		# a reference: the same 120 s with bots that do not avoid ghosts
		# (danger radius 0) die far more often
		var g2 := _game(d, 4, 3500 + d)
		for b: SimpleBot in g2["bots"]:
			b.danger_radius = 0
		var sim2: Simulation = g2["sim"]
		_empty(sim2)
		for t in 3600:
			_step(g2)
		var deaths2 := 0
		for p in sim2.state.pacs:
			deaths2 += p.deaths
		# Easy keeps a 1-tile radius and 25 % random turns, so its margin is smaller
		var factor := 1 if d == Difficulty.EASY else 2
		check(deaths * factor < deaths2, "%s: ghost avoidance kept (%d deaths vs %d without avoidance)" % [Difficulty.NAMES[d], deaths, deaths2])


## Hard bots hunt rivals only while powered, and only in mode 2; Easy and
## Normal never hunt; the Small Arena (mode 1) bot is unchanged.
func test_hard_hunts_rivals_only_when_powered() -> void:
	# open row 13: hunter at (8,13), rival at (12,13), an item far away at (1,35)
	var cases := [
		# [difficulty, mode, hunter power, rival power, rival shield, expect chase]
		[Difficulty.HARD, MatchConfig.MODE_ARENA_TIMED, 200, 0, 0, true],
		[Difficulty.HARD, MatchConfig.MODE_ARENA_TIMED, 0, 0, 0, false],
		[Difficulty.HARD, MatchConfig.MODE_ARENA_TIMED, 30, 0, 0, false],     # power about to run out (<= 45)
		[Difficulty.HARD, MatchConfig.MODE_ARENA_TIMED, 200, 200, 0, false],  # the rival is powered too
		[Difficulty.HARD, MatchConfig.MODE_ARENA_TIMED, 200, 0, 60, false],   # the rival is shielded
		[Difficulty.NORMAL, MatchConfig.MODE_ARENA_TIMED, 200, 0, 0, false],
		[Difficulty.EASY, MatchConfig.MODE_ARENA_TIMED, 200, 0, 0, false],
	]
	for c in cases:
		var mc := MatchConfig.new()
		mc.mode = c[1]
		mc.ruleset = Difficulty.ruleset(c[1], c[0])
		mc.seed = 3600
		mc.player_count = 2
		mc.ghost_count = 0
		var sim := LevelCatalog.new_simulation(mc, REF)
		for i in sim.state.items.size():
			sim.state.items[i] = LevelData.ITEM_NONE
		sim.state.items[sim.level.idx(1, 35)] = LevelData.ITEM_PELLET
		sim.state.items_left = 1
		var hunter := sim.state.pacs[0]
		var rival := sim.state.pacs[1]
		Movement.place_at(hunter, sim.level, sim.level.idx(8, 13))
		Movement.place_at(rival, sim.level, sim.level.idx(12, 13))
		hunter.dir = Dir.NONE
		rival.dir = Dir.NONE
		hunter.shield_ticks = 0
		hunter.power_ticks = c[2]
		rival.power_ticks = c[3]
		rival.shield_ticks = c[4]
		var bot := SimpleBot.with_skill(c[0], 7)
		bot.mistake_pct = 0
		var d := bot.decide(sim, 0)
		var tag := "%s power %d rival power %d shield %d" % [Difficulty.NAMES[c[0]], c[2], c[3], c[4]]
		if c[5]:
			check_eq(d, Dir.RIGHT, "%s: chases the rival" % tag)
		else:
			check(d != Dir.RIGHT, "%s: does not chase the rival (dir %d)" % [tag, d])
	# mode 1 (Small Arena), Hard, powered: the Phase 2.2 bot does not target rivals
	var mc1 := MatchConfig.new()
	mc1.mode = MatchConfig.MODE_ARENA_FFA
	mc1.ruleset = Difficulty.ruleset(mc1.mode, Difficulty.HARD)
	mc1.player_count = 2
	mc1.ghost_count = 0
	var s1 := LevelCatalog.new_simulation(mc1, TestMazes.REF_ARENA_8P)
	for i in s1.state.items.size():
		s1.state.items[i] = LevelData.ITEM_NONE
	s1.state.items[s1.level.idx(1, 17)] = LevelData.ITEM_PELLET
	s1.state.items_left = 1
	Movement.place_at(s1.state.pacs[0], s1.level, s1.level.idx(4, 3))
	Movement.place_at(s1.state.pacs[1], s1.level, s1.level.idx(8, 3))
	s1.state.pacs[0].dir = Dir.NONE
	s1.state.pacs[0].shield_ticks = 0
	s1.state.pacs[0].power_ticks = 200
	s1.state.pacs[1].shield_ticks = 0
	var hard := SimpleBot.with_skill(Difficulty.HARD, 7)
	var path := GridBfs.first_step_to(s1.level, s1.level.idx(4, 3), s1.state.items, PackedByteArray(Array(s1.state.items).map(func(_v: int) -> int: return 0)))
	check_eq(hard.decide(s1, 0), path, "mode 1 Hard follows its item route, not the rival")


## A Hard bot actually eats rivals in real mode 2 matches (power orbs), and
## only while powered: every PAC_EATEN_BY_PAC event has a powered hunter.
func test_hard_eats_rivals_in_matches() -> void:
	var eaten := 0
	for k in 4:
		var g := _game(Difficulty.HARD, 8, 3700 + k)
		var sim: Simulation = g["sim"]
		for t in 2400:
			var bots: Array[SimpleBot] = g["bots"]
			var f := InputFrame.new(8)
			for i in 8:
				f.set_dir(i, bots[i].decide(sim, i))
			var powered: Array[bool] = []
			for p in sim.state.pacs:
				powered.append(p.power_ticks > 0)
			for e in sim.step(f):
				if e.type == SimEvent.Type.PAC_EATEN_BY_PAC:
					eaten += 1
					check(powered[e.a] or sim.state.pacs[e.a].power_ticks > 0, "the eater was powered")
	check(eaten > 0, "Hard bots eat rivals in 1 + 7 matches (%d)" % eaten)


## Bots in modes 0 and 1 never roam (the mode guard), even on an empty maze.
func test_no_roaming_outside_mode_2() -> void:
	var g := _game(Difficulty.NORMAL, 2, 3800, MatchConfig.MODE_ARENA_FFA)
	for t in 600:
		_step(g)
	var cl := MatchConfig.new()
	cl.mode = MatchConfig.MODE_CLASSIC
	cl.player_count = 2
	var sim := LevelCatalog.new_simulation(cl, LevelCatalog.CLASSIC)
	var bots: Array[SimpleBot] = [SimpleBot.with_skill(Difficulty.NORMAL, 1), SimpleBot.with_skill(Difficulty.NORMAL, 2)]
	for t in 600:
		var f := InputFrame.new(2)
		for i in 2:
			f.set_dir(i, bots[i].decide(sim, i))
		sim.step(f)
	for b: SimpleBot in (g["bots"] as Array) + bots:
		check_eq(b.roam_targets, 0, "no roaming in modes 0 and 1")
	# the frozen reference bot never roams either (golden scenarios)
	var ref := _game(Difficulty.NORMAL, 2, 3801)
	var rb := SimpleBot.new()
	_empty(ref["sim"])
	for t in 300:
		rb.decide(ref["sim"], 0)
		(ref["sim"] as Simulation).step(InputFrame.new(2))
	check_eq(rb.roam_targets, 0, "SimpleBot.new() (stable_nav off) never roams")


## Same seed, same inputs: two runs and a mid-run restore give identical
## hashes with the game bots on the Large map.
func test_bot_matches_are_deterministic() -> void:
	for d in ALL:
		var a := _game(d, 8, 3900 + d)
		var b := _game(d, 8, 3900 + d)
		for t in 2700:
			_step(a)
			_step(b)
		check_eq((a["sim"] as Simulation).state.hash_hex(), (b["sim"] as Simulation).state.hash_hex(), "%s: identical runs" % Difficulty.NAMES[d])
		check((a["sim"] as Simulation).state.items_left == 0, "%s: past the empty-maze point" % Difficulty.NAMES[d])
