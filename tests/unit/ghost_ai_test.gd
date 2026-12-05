extends TestCase
## Phase 4.2-4.3: version 4 ghost AI (tiers, personalities, multiplayer
## targeting with hysteresis, relative fright).


static func _sim(d: int, lvl: LevelData, players: int = 2, mode: int = MatchConfig.MODE_ARENA_TIMED) -> Simulation:
	var cfg := MatchConfig.new()
	cfg.mode = mode
	cfg.seed = 77
	cfg.player_count = players
	cfg.ruleset = Difficulty.ruleset(mode, d)
	var sim := Simulation.new(cfg, lvl)
	sim.state.phase_index = 1   # chase
	return sim


static func _put(lvl: LevelData, a: ActorState, tile: int, dir: int = Dir.NONE) -> void:
	Movement.place_at(a, lvl, tile)
	a.dir = dir


static func _walkable(lvl: LevelData) -> PackedInt32Array:
	var out := PackedInt32Array()
	for t in lvl.width * lvl.height:
		if lvl.is_walkable_tile(t):
			out.append(t)
	return out


func test_tiers_by_difficulty_and_mode() -> void:
	var lvl := TestMazes.arena_8p()
	check_eq(_sim(Difficulty.EASY, lvl).ghost_tier, 0, "Easy: tier 0")
	check_eq(_sim(Difficulty.NORMAL, lvl).ghost_tier, 1, "Normal: tier 1")
	check_eq(_sim(Difficulty.HARD, lvl).ghost_tier, 2, "Hard: tier 2")
	check_eq(_sim(Difficulty.HARD, ClassicMazes.maze(0), 1, MatchConfig.MODE_CLASSIC).ghost_tier, -1, "Classic keeps the legacy brain (P4)")


## Tier 0 is the legacy brain: same direction and same RNG use.
func test_tier_0_is_the_legacy_brain() -> void:
	var lvl := LevelCatalog.first_level(LevelCatalog.ARENA_LARGE)
	var a := _sim(Difficulty.EASY, lvl)
	var b := _sim(Difficulty.EASY, lvl)
	var walk := _walkable(lvl)
	for k in 200:
		for s: Simulation in [a, b]:
			_put(lvl, s.state.ghosts[0], walk[(k * 13) % walk.size()], Dir.ORDER[k % 4])
			_put(lvl, s.state.pacs[0], walk[(k * 41 + 7) % walk.size()], Dir.ORDER[(k + 1) % 4])
			s.state.ghosts[0].mode = GhostState.MODE_FRIGHTENED if k % 5 == 0 else GhostState.MODE_ACTIVE
		check_eq(GhostAI.choose_dir(a, a.state.ghosts[0]), GhostBrain.choose_dir(b, b.state.ghosts[0]), "case %d" % k)
	check_eq(a.state.rng.get_state(), b.state.rng.get_state(), "same RNG use")


## Tier 1 Stalker steps along a shortest path to the pac from anywhere on the
## Large map (it may not reverse), where straight-line steering often does not.
func test_tier_1_stalker_follows_shortest_paths() -> void:
	var lvl := LevelCatalog.first_level(LevelCatalog.ARENA_LARGE)
	var sim := _sim(Difficulty.NORMAL, lvl)
	var g := sim.state.ghosts[0]
	check_eq(GhostAI.personality(g), GhostAI.STALKER)
	sim.state.pacs[1].alive = false
	var walk := _walkable(lvl)
	var shortest := 0
	var differs := 0
	var cases := 0
	for k in 300:
		var gt := walk[(k * 17 + 3) % walk.size()]
		var pt := walk[(k * 53 + 11) % walk.size()]
		if gt == pt or JunctionGraph.exits(lvl, gt) < 3:
			continue
		cases += 1
		_put(lvl, g, gt)
		_put(lvl, sim.state.pacs[0], pt)
		var d := GhostAI.choose_dir(sim, g)
		var f := DistanceField.from(lvl, pt)
		var nxt := lvl.idx(gt % lvl.width + Dir.DX[d], gt / lvl.width + Dir.DY[d])
		if f[nxt] == f[gt] - 1:
			shortest += 1
		if d != GhostBrain.choose_dir(sim, g):
			differs += 1
	check(cases > 50, "junction cases (%d)" % cases)
	check_eq(shortest, cases, "every decision is a shortest-path step")
	check(differs > 0, "differs from straight-line steering in %d of %d cases" % [differs, cases])


func test_personality_targets() -> void:
	var lvl := LevelCatalog.first_level(LevelCatalog.ARENA_LARGE)
	var sim := _sim(Difficulty.NORMAL, lvl)
	var p := sim.state.pacs[0]
	var walk := _walkable(lvl)
	var pt := walk[walk.size() / 2]
	_put(lvl, p, pt, Dir.LEFT)
	var gs := sim.state.ghosts
	for g in gs:
		g.mode = GhostState.MODE_ACTIVE
	var far := walk[0]
	var stalker := gs[0]
	_put(lvl, stalker, far)
	sim.state.ghost_target[0] = p.id
	check_eq(GhostAI.chase_tile(sim, stalker, p, far), pt, "Stalker: the pac's tile")
	var amb := gs[1]
	check_eq(GhostAI.chase_tile(sim, amb, p, far), DistanceField.nearest_walkable(lvl, p.tx - GhostAI.AMBUSH_AHEAD, p.ty), "Ambusher: 4 tiles ahead")
	var fl := gs[2]
	var px := p.tx - GhostAI.FLANK_PIVOT
	check_eq(GhostAI.chase_tile(sim, fl, p, far), DistanceField.nearest_walkable(lvl, 2 * px - stalker.tx, 2 * p.ty - stalker.ty), "Flanker: pivot reflected from the Stalker")
	var dr := gs[3]
	var behind := JunctionGraph.of(lvl).walk(lvl, pt, Dir.RIGHT)[0]
	check_eq(GhostAI.chase_tile(sim, dr, p, behind), behind, "Drifter behind the pac: holds the junction it left")
	check_eq(GhostAI.chase_tile(sim, dr, p, far), pt if DistanceField.between(lvl, far, behind) >= DistanceField.between(lvl, far, pt) else behind, "Drifter: the junction behind only when nearer than the pac")
	for g in gs:
		var c := GhostAI.scatter_tile(lvl, g)
		check(lvl.is_walkable_tile(c), "corner %d walkable" % g.id)


func test_target_ignores_powered_and_dead_pacs() -> void:
	var lvl := TestMazes.arena_8p()
	var sim := _sim(Difficulty.NORMAL, lvl, 3)
	var here := _walkable(lvl)[20]
	var ps := sim.state.pacs
	var order := [0, 1, 2]
	order.sort_custom(func(a: int, b: int) -> bool: return DistanceField.between(lvl, here, lvl.idx(ps[a].tx, ps[a].ty)) < DistanceField.between(lvl, here, lvl.idx(ps[b].tx, ps[b].ty)))
	ps[order[0]].power_ticks = 50
	ps[order[1]].alive = false
	var g := sim.state.ghosts[0]
	check(GhostAI.select_target(sim, g, here) == ps[order[2]], "the only alive unpowered pac")
	ps[order[2]].power_ticks = 1
	check(GhostAI.select_target(sim, g, here) == null, "nobody to hunt")
	check_eq(int(sim.state.ghost_target[0]), GhostAI.NO_TARGET, "target cleared")


## Long v4 runs on each tier: no ghost ever stops in a corridor or leaves the
## walkable graph, and the run is deterministic.
func test_v4_runs_are_sound_and_deterministic() -> void:
	for d in [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]:
		var sc := ["t", MatchConfig.MODE_ARENA_TIMED, 900 + d, 6, 4, 1800, "bot", LevelCatalog.ARENA_LARGE, d]
		var a := DeterminismSuite.run_scenario(sc, 4)
		var b := DeterminismSuite.run_scenario(sc, 4)
		check_eq(a["final"], b["final"], "%s: deterministic" % Difficulty.NAMES[d])
		check_eq(a["ticks_run"], 1800)


## Tier 2 pincer: the closest hunter chases, the others take distinct
## cut-off junctions near the pac, away from it, preferring ones they reach
## before the pac; a lone hunter just chases.
func test_tier_2_pincer_assignment() -> void:
	var lvl := LevelCatalog.first_level(LevelCatalog.ARENA_LARGE)
	var sim := _sim(Difficulty.HARD, lvl)
	var jg := JunctionGraph.of(lvl)
	var walk := _walkable(lvl)
	var p := sim.state.pacs[0]
	var gs := sim.state.ghosts
	var ps := sim.config.ruleset.pac_speed
	var gsp := sim.config.ruleset.ghost_speed
	var cases := 0
	var feasible_cases := 0
	for k in 60:
		var pt := walk[(k * 37 + 9) % walk.size()]
		if jg.is_junction[pt] == 1 or JunctionGraph.exits(lvl, pt) != 2:
			continue
		_put(lvl, p, pt, Dir.NONE)
		var field := DistanceField.from(lvl, pt)
		# lead next to the pac, two more hunters farther away
		var spots: Array[int] = []
		for w in walk:
			if field[w] == 1 and spots.is_empty():
				spots.append(w)
		for w in walk:
			if field[w] >= 10 and field[w] <= 20 and spots.size() < 3:
				spots.append(w)
		if spots.size() < 3:
			continue
		for i in 3:
			_put(lvl, gs[i], spots[i])
			gs[i].mode = GhostState.MODE_ACTIVE
			sim.state.ghost_target[i] = p.id
		gs[3].mode = GhostState.MODE_HOUSE
		check_eq(GhostAI.pincer_tile(sim, gs[0], p), -1, "the lead chases directly")
		var cands := GhostAI.cut_junctions(lvl, pt, spots[0])
		var from_lead := DistanceField.from(lvl, spots[0])
		for e in cands:
			check(field[e] <= GhostAI.CUT_RANGE and from_lead[e] >= from_lead[pt], "a cut-off candidate near the pac, away from the lead")
		var a := GhostAI.pincer_tile(sim, gs[1], p)
		var b := GhostAI.pincer_tile(sim, gs[2], p)
		for e in [a, b]:
			check(e == -1 or cands.has(e), "a cut-off junction (%d)" % e)
		check(a == -1 or a != b, "distinct junctions")
		check(a >= 0 or b >= 0, "a pincer formed at %d" % pt)
		# a helper that can beat the pac to some candidate takes one it beats it to
		for i in [1, 2]:
			var e := a if i == 1 else b
			if e < 0:
				continue
			var gd := DistanceField.from(lvl, spots[i])
			var can_beat := false
			for c in cands:
				if (i == 2 and c == a):
					continue
				if field[c] * gsp > gd[c] * ps:
					can_beat = true
			if can_beat:
				feasible_cases += 1
				check(field[e] * gsp > gd[e] * ps, "ghost %d gets to its junction before the pac" % i)
		sim.state.ghost_target[1] = GhostAI.NO_TARGET
		sim.state.ghost_target[2] = GhostAI.NO_TARGET
		check_eq(GhostAI.pincer_tile(sim, gs[0], p), -1, "alone: no pincer")
		cases += 1
	check(cases >= 5, "pincer cases (%d)" % cases)
	check(feasible_cases >= 1, "a feasible cut-off was tested (%d)" % feasible_cases)


## Tier 2 lets two ghosts share a pac (the pincer pair); tier 1 spreads them.
func test_tier_2_pairs_up() -> void:
	var lvl := LevelCatalog.first_level(LevelCatalog.ARENA_LARGE)
	for d in [Difficulty.NORMAL, Difficulty.HARD]:
		var sim := _sim(d, lvl)
		var walk := _walkable(lvl)
		var here := walk[walk.size() / 2]
		var f := DistanceField.from(lvl, here)
		var near := -1
		var far := -1
		for w in walk:
			if near < 0 and f[w] == 5:
				near = w
			if far < 0 and f[w] == 9:
				far = w
		_put(lvl, sim.state.pacs[0], near)
		_put(lvl, sim.state.pacs[1], far)
		for o in sim.state.ghosts:
			o.mode = GhostState.MODE_HOUSE
		var other := sim.state.ghosts[1]
		other.mode = GhostState.MODE_ACTIVE
		sim.state.ghost_target[1] = 0
		var g := sim.state.ghosts[0]
		g.mode = GhostState.MODE_ACTIVE
		var t := GhostAI.select_target(sim, g, here)
		if d == Difficulty.NORMAL:
			check(t == sim.state.pacs[1], "tier 1: the spread cost sends it to the free pac")
		else:
			check(t == sim.state.pacs[0], "tier 2: joins the hunter on the nearer pac")
