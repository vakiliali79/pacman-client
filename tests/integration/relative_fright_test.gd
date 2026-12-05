extends TestCase
## Phase 4.3 (P3): relative fright in the version 4 Arena modes, multiplayer
## target selection with hysteresis, and its version 4 state.


static func _sim(version: int = SimVersion.SIM_VERSION, players: int = 2, d: int = Difficulty.NORMAL) -> Simulation:
	var cfg := MatchConfig.new()
	cfg.sim_version = version
	cfg.mode = MatchConfig.MODE_ARENA_TIMED
	cfg.seed = 4300
	cfg.player_count = players
	cfg.ruleset = Difficulty.ruleset(cfg.mode, d, version)
	var sim := Simulation.new(cfg, LevelCatalog.first_level(LevelCatalog.ARENA_LARGE))
	for p in sim.state.pacs:
		p.shield_ticks = 0
	for g in sim.state.ghosts:   # all out of the house, far away
		Movement.place_at(g, sim.level, _walk(sim.level)[g.id])
		g.mode = GhostState.MODE_ACTIVE
		g.dir = Dir.NONE
	return sim


static func _walk(lvl: LevelData) -> PackedInt32Array:
	var out := PackedInt32Array()
	for t in lvl.width * lvl.height:
		if lvl.is_walkable_tile(t):
			out.append(t)
	return out


static func _power_tile(sim: Simulation) -> int:
	for t in sim.state.items.size():
		if sim.state.items[t] == LevelData.ITEM_POWER:
			return t
	return -1


static func _events(evs: Array, type: int) -> Array:
	return evs.filter(func(e: SimEvent) -> bool: return e.type == type)


## A corridor tile with both neighbours along one axis open (for head-on tests).
static func _straight(lvl: LevelData) -> int:
	for t in _walk(lvl):
		var m := lvl.pac_dirs[t]
		if m == (1 << Dir.LEFT) | (1 << Dir.RIGHT):
			return t
	return -1


func test_power_orb_does_not_frighten_globally() -> void:
	var sim := _sim()
	var lvl := sim.level
	var t := _power_tile(sim)
	check(t >= 0, "an orb on the map")
	var field := DistanceField.from(lvl, t)
	var near := -1
	var far := -1
	for w in _walk(lvl):
		if near < 0 and field[w] >= 2 and field[w] <= 4:
			near = w
		if far < 0 and field[w] > GhostAI.FLEE_RADIUS + 4:
			far = w
	var gn := sim.state.ghosts[0]
	var gf := sim.state.ghosts[1]
	Movement.place_at(gn, lvl, near); gn.dir = Dir.LEFT
	Movement.place_at(gf, lvl, far); gf.dir = Dir.LEFT
	gn.force_reverse = false
	gf.force_reverse = false
	var p := sim.state.pacs[0]
	Movement.place_at(p, lvl, t)
	sim._pickup(p, t)
	check_eq(p.power_ticks, sim.config.ruleset.fright_ticks, "the eater is Charged")
	for g in sim.state.ghosts:
		check(g.mode != GhostState.MODE_FRIGHTENED, "ghost %d not globally frightened" % g.id)
	check(gn.force_reverse, "a ghost near the eater turns round")
	check(not gf.force_reverse, "a far ghost keeps going")


## Version 3 Arena keeps the global fright (frozen behaviour).
func test_v3_arena_keeps_global_fright() -> void:
	var sim := _sim(3)
	check_eq(sim.ghost_tier, -1)
	var t := _power_tile(sim)
	sim._pickup(sim.state.pacs[0], t)
	for g in sim.state.ghosts:
		check_eq(g.mode, GhostState.MODE_FRIGHTENED, "v3 ghost %d frightened" % g.id)


## A ghost near a Charged pac flees it (and moves at fright speed); a ghost
## near only an uncharged pac hunts that one.
func test_flee_only_the_charged_pac() -> void:
	for tier in [Difficulty.NORMAL, Difficulty.HARD]:
		var sim := _sim(SimVersion.SIM_VERSION, 2, tier)
		var lvl := sim.level
		var r := sim.config.ruleset
		var g := sim.state.ghosts[0]
		var a := sim.state.pacs[0]
		var b := sim.state.pacs[1]
		b.alive = false
		sim.state.phase_index = 1   # chase
		var walk := _walk(lvl)
		var checked := 0
		for k in 3000:
			var gt := walk[(k * 29 + 5) % walk.size()]
			var pt := walk[(k * 61 + 13) % walk.size()]
			var dist := DistanceField.between(lvl, gt, pt)
			if JunctionGraph.exits(lvl, gt) < 3 or dist < 2 or dist > GhostAI.FLEE_RADIUS:
				continue
			Movement.place_at(g, lvl, gt); g.dir = Dir.NONE
			Movement.place_at(a, lvl, pt)
			var f := DistanceField.from(lvl, pt)
			a.power_ticks = 100
			var away := GhostAI.choose_dir(sim, g)
			var after := f[lvl.idx(g.tx + Dir.DX[away], g.ty + Dir.DY[away])]
			check(after > dist - 1, "tier %d: fleeing does not step towards the Charged pac" % tier)
			check_eq(sim._ghost_speed(g), r.ghost_fright_speed if lvl.tunnel[gt] == 0 else mini(r.ghost_fright_speed, r.ghost_tunnel_speed), "fright speed while fleeing")
			a.power_ticks = 0
			var towards := GhostAI.choose_dir(sim, g)
			check_eq(f[lvl.idx(g.tx + Dir.DX[towards], g.ty + Dir.DY[towards])], dist - 1, "tier %d: hunts the uncharged pac" % tier)
			checked += 1
		check(checked > 20, "cases checked (%d)" % checked)


## Collisions with two pacs: the Charged pac eats a ghost (chain scoring); the
## same kind of ghost still kills the uncharged pac elsewhere.
func test_collisions_with_a_charged_and_an_uncharged_pac() -> void:
	var sim := _sim()
	var lvl := sim.level
	var r := sim.config.ruleset
	var a := sim.state.pacs[0]
	var b := sim.state.pacs[1]
	var walk := _walk(lvl)
	var ta := walk[40]
	var tb := walk[walk.size() - 40]
	check(DistanceField.between(lvl, ta, tb) > 2 * GhostAI.FLEE_RADIUS, "the two pacs are far apart")
	Movement.place_at(a, lvl, ta)
	Movement.place_at(b, lvl, tb)
	a.power_ticks = 200
	var g0 := sim.state.ghosts[0]
	var g1 := sim.state.ghosts[1]
	Movement.place_at(g0, lvl, ta)
	Movement.place_at(g1, lvl, tb)
	var evs := sim.step(InputFrame.new(2))
	var eaten := _events(evs, SimEvent.Type.GHOST_EATEN)
	check_eq(eaten.size(), 1, "one ghost eaten")
	check_eq(g0.mode, GhostState.MODE_EATEN, "the ghost on the Charged pac is eaten")
	if eaten.size() == 1:
		check_eq(eaten[0].c, r.score_ghost_base, "first ghost of the chain")
	check_eq(a.ghost_chain, 1)
	check(not b.alive, "the uncharged pac is killed by the other ghost")
	check(a.alive, "the Charged pac survives")
	# a second ghost onto the Charged pac: chain doubles
	var g2 := sim.state.ghosts[2]
	Movement.place_at(g2, lvl, lvl.idx(a.tx, a.ty))
	eaten = _events(sim.step(InputFrame.new(2)), SimEvent.Type.GHOST_EATEN)
	check(g2.mode == GhostState.MODE_EATEN and eaten.size() == 1, "second ghost eaten")
	if eaten.size() == 1:
		check_eq(eaten[0].c, r.score_ghost_base << 1, "second ghost of the chain")


## Uncharged and shielded: unchanged rules.
func test_shielded_pac_survives_active_ghost() -> void:
	var sim := _sim()
	var a := sim.state.pacs[0]
	a.shield_ticks = 30
	Movement.place_at(sim.state.ghosts[0], sim.level, sim.level.idx(a.tx, a.ty))
	sim.step(InputFrame.new(2))
	check(a.alive, "spawn shield still protects")


func test_target_hysteresis() -> void:
	var sim := _sim(SimVersion.SIM_VERSION, 3)
	var lvl := sim.level
	var ps := sim.state.pacs
	var g := sim.state.ghosts[0]
	for o in sim.state.ghosts:
		if o != g:
			o.mode = GhostState.MODE_HOUSE   # no spread effects
	var walk := _walk(lvl)
	var here := walk[walk.size() / 2]
	var f := DistanceField.from(lvl, here)
	var by_dist: Array = []
	for w in walk:
		if f[w] >= 6 and f[w] <= 30:
			by_dist.append(w)
	by_dist.sort_custom(func(x: int, y: int) -> bool: return f[x] < f[y] or (f[x] == f[y] and x < y))
	var near: int = by_dist[0]
	var mid: int = by_dist[by_dist.size() / 2]
	var far: int = by_dist[by_dist.size() - 1]
	for p in ps:
		p.score = 0
	ps[2].alive = false
	Movement.place_at(ps[0], lvl, near)
	Movement.place_at(ps[1], lvl, far)
	check(GhostAI.select_target(sim, g, here) == ps[0], "the nearest first")
	check_eq(sim.state.ghost_lock_until[0], sim.state.tick + GhostAI.LOCK_TICKS, "locked for 3 s")
	# pac 1 becomes much closer: still locked
	Movement.place_at(ps[0], lvl, far)
	Movement.place_at(ps[1], lvl, near)
	check(GhostAI.select_target(sim, g, here) == ps[0], "kept while locked")
	sim.state.tick += GhostAI.LOCK_TICKS
	check(GhostAI.select_target(sim, g, here) == ps[1], "switched after the lock for a clearly better target")
	# after the lock, a marginally better target is not enough
	sim.state.tick += GhostAI.LOCK_TICKS
	var t1 := lvl.idx(ps[1].tx, ps[1].ty)
	var alt := -1
	for w in by_dist:
		if f[w] == f[t1] - 1:
			alt = w
			break
	if alt >= 0:
		Movement.place_at(ps[0], lvl, alt)
		check(GhostAI.select_target(sim, g, here) == ps[1], "1 tile better is within the switch margin")
	# a target that becomes Charged is dropped at once
	ps[1].power_ticks = 50
	check(GhostAI.select_target(sim, g, here) == ps[0], "a Charged target is dropped even while locked")


## The targeting state is v4-only: serialized in trailer 2, absent in v3
## and Classic, and survives a round trip.
func test_targeting_state_trailer() -> void:
	var v4 := _sim()
	check_eq(v4.state.ghost_target.size(), v4.config.ghost_count, "v4 Arena tier 1 has targets")
	v4.state.ghost_target[1] = 1
	v4.state.ghost_lock_until[1] = 1234
	var back := SimState.deserialize(v4.state.serialize())
	check_eq(back.ghost_target, v4.state.ghost_target)
	check_eq(back.ghost_lock_until, v4.state.ghost_lock_until)
	check_eq(back.serialize(), v4.state.serialize(), "byte round trip")
	check(_sim(3).state.ghost_target.is_empty(), "v3: no targeting state")
	check(_sim(SimVersion.SIM_VERSION, 2, Difficulty.EASY).state.ghost_target.is_empty(), "tier 0: no targeting state")


## Pressure spread (plan 4.3 exit): 8 pacs, 6 ghosts, tier 1, Large map. No
## pac is hunted by more than ceil(ghosts / 2) ghosts for more than 10 s in a
## row.
func test_pressure_spread_8_players() -> void:
	for seed in [43001, 43002]:
		var cfg := MatchConfig.new()
		cfg.mode = MatchConfig.MODE_ARENA_TIMED
		cfg.seed = seed
		cfg.player_count = 8
		cfg.ghost_count = 6
		var sim := Simulation.new(cfg, LevelCatalog.first_level(LevelCatalog.ARENA_LARGE))
		var bots: Array[SimpleBot] = []
		for i in 8:
			bots.append(SimpleBot.new())
		var cap := ceili(cfg.ghost_count / 2.0)
		var run := PackedInt32Array()
		run.resize(8)
		var worst := 0
		for t in 5400:
			var f := InputFrame.new(8)
			for i in 8:
				f.set_dir(i, bots[i].decide(sim, i))
			sim.step(f)
			var count := PackedInt32Array()
			count.resize(8)
			for g in sim.state.ghosts:
				var tg := int(sim.state.ghost_target[g.id])
				if g.mode == GhostState.MODE_ACTIVE and tg != GhostAI.NO_TARGET and not sim.is_scatter():
					count[tg] += 1
			for s in 8:
				run[s] = run[s] + 1 if count[s] > cap else 0
				worst = maxi(worst, run[s])
			if sim.state.ended:
				break
		print("    seed %d: longest over-cap pressure %.1f s" % [seed, worst / 30.0])
		check(worst <= 10 * Simulation.HZ, "seed %d: over-cap pressure %.1f s" % [seed, worst / 30.0])


## View: in v4 Arena an ACTIVE ghost looks frightened to the player exactly
## while the player is Charged; v3 Arena keeps the global frightened look.
func test_fright_look_follows_the_human_charge() -> void:
	for version in [SimVersion.SIM_VERSION, 3]:
		var setup := GameSetup.arena(Difficulty.NORMAL, 3)
		setup.sim_version = version
		var s := GameSession.new(setup)
		var g := s.sim.state.ghosts[0]
		g.mode = GhostState.MODE_ACTIVE
		var h := s.human()
		check_eq(ActorsLayer.fright_ticks_for_human(s, g), 0, "v%d: not edible" % version)
		h.power_ticks = 120
		check_eq(ActorsLayer.fright_ticks_for_human(s, g), 120 if version >= 4 else 0, "v%d: Charged human" % version)
		h.power_ticks = 0
		s.sim.state.pacs[1].power_ticks = 120
		check_eq(ActorsLayer.fright_ticks_for_human(s, g), 0, "v%d: another pac Charged: still dangerous to you" % version)
		g.mode = GhostState.MODE_FRIGHTENED
		g.mode_ticks = 30
		check_eq(ActorsLayer.fright_ticks_for_human(s, g), 30, "v%d: the global frightened mode" % version)
