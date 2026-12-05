extends TestCase
## One or more tests per gameplay rule (Phase 1). Scenarios are built by
## placing actors directly, so each test isolates a single rule.


func _cfg(mode: int, players: int, ghosts: int, seed: int = 1) -> MatchConfig:
	var cfg := MatchConfig.new()
	cfg.mode = mode
	cfg.seed = seed
	cfg.player_count = players
	cfg.ghost_count = ghosts
	return cfg


## Open arena (no house), ghosts always chasing, no bonus.
func _open(players: int, ghosts: int, seed: int = 1, mode: int = MatchConfig.MODE_ARENA_FFA, version: int = SimVersion.SIM_VERSION) -> Simulation:
	var cfg := _cfg(mode, players, ghosts, seed)
	cfg.sim_version = version
	cfg.ruleset.phase_schedule = PackedInt32Array()
	cfg.ruleset.bonus_at_percent = PackedInt32Array()
	return Simulation.new(cfg, TestMazes.open_arena())


func _place(sim: Simulation, a: ActorState, x: int, y: int, dir: int = Dir.NONE, prog: int = 0) -> void:
	Movement.place_at(a, sim.level, sim.level.idx(x, y))
	a.dir = dir
	a.prog = prog


## Removes the item under (x, y) so a test can place an actor there without scoring.
func _clear(sim: Simulation, x: int, y: int) -> void:
	var t := sim.level.idx(x, y)
	if sim.state.items[t] != LevelData.ITEM_NONE:
		sim.state.items[t] = LevelData.ITEM_NONE
		sim.state.items_left -= 1



func _steps(sim: Simulation, n: int, inputs: Dictionary = {}) -> Array[SimEvent]:
	var out: Array[SimEvent] = []
	for i in n:
		var f := InputFrame.new(sim.config.player_count)
		if i == 0:
			for slot in inputs:
				f.set_dir(slot, inputs[slot])
		out.append_array(sim.step(f))
	return out


func _of(events: Array[SimEvent], t: int) -> Array[SimEvent]:
	return events.filter(func(e: SimEvent) -> bool: return e.type == t)


# --- level structure -----------------------------------------------------------

func test_house_exit_tunnel_and_bonus_tile() -> void:
	var lvl := TestMazes.arena_small()
	check_eq(lvl.house_exit, lvl.idx(10, 6), "exit above the gate")
	check_eq(lvl.house_target, lvl.idx(10, 8))
	check_eq(lvl.bonus_tile, lvl.idx(10, 11))
	for x in [0, 1, 2, 18, 19, 20]:
		check_eq(lvl.tunnel[lvl.idx(x, 9)], 1, "tunnel at x=%d" % x)
	check_eq(lvl.tunnel[lvl.idx(4, 9)], 0)
	check(not TestMazes.open_arena().has_house(), "open arena has no house")


# --- ghost house -----------------------------------------------------------------

func test_ghosts_leave_house_in_release_order() -> void:
	var sim := Simulation.new(_cfg(MatchConfig.MODE_ARENA_FFA, 1, 4), TestMazes.arena_small())
	var left_at := {}
	for t in 600:
		for e in _of(sim.step(InputFrame.new(1)), SimEvent.Type.GHOST_LEFT_HOUSE):
			left_at[e.a] = t
	check_eq(left_at.size(), 4, "all ghosts left: %s" % str(left_at))
	var step := sim.config.ruleset.ghost_release_step
	for i in range(1, 4):
		check(left_at.get(i, 0) >= i * step, "ghost %d not released before its timer" % i)
		check(left_at.get(i, 0) > left_at.get(i - 1, 0), "release order")


func test_eaten_ghost_returns_home_and_leaves_again() -> void:
	var sim := Simulation.new(_cfg(MatchConfig.MODE_ARENA_FFA, 1, 1), TestMazes.arena_small())
	var g := sim.state.ghosts[0]
	var p := sim.state.pacs[0]
	_steps(sim, 60)
	check_eq(g.mode, GhostState.MODE_ACTIVE, "ghost out")
	# put a frightened ghost on the powered pac's tile
	p.power_ticks = 100
	g.mode = GhostState.MODE_FRIGHTENED
	g.mode_ticks = 100
	_place(sim, g, p.tx, p.ty, Dir.NONE)
	var ev := _steps(sim, 1)
	check_eq(_of(ev, SimEvent.Type.GHOST_EATEN).size(), 1, "ghost eaten")
	check_eq(g.mode, GhostState.MODE_EATEN)
	var back := -1
	var out := -1
	for t in 400:
		ev = sim.step(InputFrame.new(1))
		if back < 0 and _of(ev, SimEvent.Type.GHOST_RESPAWNED).size() > 0:
			back = t
			check_eq(sim.level.idx(g.tx, g.ty), sim.level.house_target, "eyes reach the house")
		if back >= 0 and _of(ev, SimEvent.Type.GHOST_LEFT_HOUSE).size() > 0:
			out = t
			break
	check(back >= 0, "eyes returned home")
	check(out > back, "ghost left the house again")


# --- scoring -----------------------------------------------------------------

func test_ghost_chain_scores_double() -> void:
	var sim := _open(1, 4)
	var p := sim.state.pacs[0]
	_place(sim, p, 3, 3)
	for x in range(3, 8):
		_clear(sim, x, 3)
	p.power_ticks = 150
	var got: Array[int] = []
	for g in sim.state.ghosts:
		g.mode = GhostState.MODE_FRIGHTENED
		g.mode_ticks = 100
		_place(sim, g, p.tx, p.ty)
		for e in _of(_steps(sim, 1), SimEvent.Type.GHOST_EATEN):
			got.append(e.c)
	check_eq(got, [200, 400, 800, 1600] as Array[int])
	check_eq(p.score, 3000)


func test_chain_resets_with_new_power_period() -> void:
	var sim := _open(1, 1)
	var p := sim.state.pacs[0]
	_place(sim, p, 3, 3)
	p.power_ticks = 2
	p.ghost_chain = 3
	_steps(sim, 3)
	check_eq(p.ghost_chain, 0, "chain cleared when power ends")


## The global fright of versions 2 and 3 (v4 Arena: relative_fright_test).
func test_power_orb_frightens_and_reverses_ghosts() -> void:
	var sim := _open(1, 2, 1, MatchConfig.MODE_ARENA_FFA, 3)
	var p := sim.state.pacs[0]
	_place(sim, p, 2, 3, Dir.LEFT)          # orb at (1,3)
	var g := sim.state.ghosts[1]
	_place(sim, g, 12, 3, Dir.RIGHT, 300)
	var ev := _steps(sim, 4, {0: Dir.LEFT})
	check_eq(_of(ev, SimEvent.Type.POWER_EATEN).size(), 1)
	check_eq(_of(ev, SimEvent.Type.POWER_EATEN)[0].c, 50)
	check_eq(g.mode, GhostState.MODE_FRIGHTENED)
	check_eq(g.dir, Dir.LEFT, "frightened ghost reversed")
	check(p.power_ticks > 0)


func test_frightened_ends_after_fright_ticks() -> void:
	var sim := _open(1, 1)
	var g := sim.state.ghosts[0]
	g.mode = GhostState.MODE_FRIGHTENED
	g.mode_ticks = 5
	_steps(sim, 5)
	check_eq(g.mode, GhostState.MODE_ACTIVE)


func test_rival_bonus_uses_victim_streak() -> void:
	var sim := _open(2, 0)
	var a := sim.state.pacs[0]
	var b := sim.state.pacs[1]
	b.streak = 1230
	b.score = 5000
	a.power_ticks = 100
	_place(sim, a, 5, 3)
	_place(sim, b, 5, 3)
	for x in range(4, 7):
		_clear(sim, x, 3)
	var ev := _of(_steps(sim, 1), SimEvent.Type.PAC_EATEN_BY_PAC)
	check_eq(ev.size(), 1)
	check_eq(ev[0].c, 500 + 123)
	check_eq(b.streak, 0, "victim loses the unbanked streak")
	check_eq(b.score, 5000, "banked score is kept")
	check(not b.alive)


func test_bonus_spawns_scores_and_expires() -> void:
	var cfg := _cfg(MatchConfig.MODE_ARENA_FFA, 1, 0)
	var sim := Simulation.new(cfg, TestMazes.arena_small())
	var p := sim.state.pacs[0]
	# eat 30 % of the items by removing them
	var need := (sim.state.items_initial * 30 + 99) / 100
	var removed := 0
	for i in sim.state.items.size():
		if removed == need:
			break
		if sim.state.items[i] == LevelData.ITEM_PELLET and i != sim.level.idx(p.tx, p.ty):
			sim.state.items[i] = LevelData.ITEM_NONE
			sim.state.items_left -= 1
			removed += 1
	var ev := _steps(sim, 1)
	check_eq(_of(ev, SimEvent.Type.BONUS_SPAWNED).size(), 1, "bonus at 30 %")
	check_eq(sim.state.bonus_ticks, cfg.ruleset.bonus_ticks)
	var bt := sim.level.bonus_tile
	_place(sim, p, bt % sim.level.width, bt / sim.level.width)
	ev = _of(_steps(sim, 1), SimEvent.Type.BONUS_EATEN)
	check_eq(ev.size(), 1)
	check_eq(ev[0].c, 100, "tier 1 bonus on level 1")
	check_eq(sim.state.bonus_ticks, 0)
	# second bonus at 70 % expires if nobody takes it
	sim.state.bonus_spawned = 1
	sim.state.bonus_ticks = 3
	_place(sim, p, 1, 1)
	ev = _steps(sim, 3)
	check_eq(_of(ev, SimEvent.Type.BONUS_EXPIRED).size(), 1)


func test_extra_life_every_10000_in_classic() -> void:
	var sim := _open(1, 0, 1, MatchConfig.MODE_CLASSIC)
	var p := sim.state.pacs[0]
	check_eq(p.next_life_at, 10000)
	p.score = 9990
	_place(sim, p, 2, 3, Dir.RIGHT)
	var ev := _of(_steps(sim, 4, {0: Dir.RIGHT}), SimEvent.Type.EXTRA_LIFE)
	check_eq(ev.size(), 1)
	check_eq(p.lives, 4)
	check_eq(p.next_life_at, 20000)
	var ffa := _open(1, 0)
	check_eq(ffa.state.pacs[0].next_life_at, 0, "no extra lives in FFA")


func test_score_equals_sum_of_scoring_events() -> void:
	var sim := Simulation.new(_cfg(MatchConfig.MODE_ARENA_FFA, 8, 4, 21), TestMazes.arena_8p())
	var bots: Array[Controller] = []
	for i in 8:
		bots.append(SimpleBot.new() if i % 2 == 0 else ScriptedController.new(i))
	var sums := PackedInt32Array()
	sums.resize(8)
	while not sim.state.ended:
		var f := InputFrame.new(8)
		for i in 8:
			f.set_dir(i, bots[i].decide(sim, i))
		for e in sim.step(f):
			if e.type in SimEvent.SCORING:
				sums[e.a] += e.c
	for p in sim.state.pacs:
		check_eq(p.score, sums[p.id], "slot %d" % p.id)


# --- Classic mode --------------------------------------------------------------

func test_classic_level_clear_awards_bonus_and_resets() -> void:
	var cfg := _cfg(MatchConfig.MODE_CLASSIC, 1, 4)
	var sim := Simulation.new(cfg, TestMazes.arena_small())
	var p := sim.state.pacs[0]
	for level in 2:
		# leave a single pellet, next to the pac
		for i in sim.state.items.size():
			sim.state.items[i] = LevelData.ITEM_NONE
		var t := sim.level.idx(2, 1)
		sim.state.items[t] = LevelData.ITEM_PELLET
		sim.state.items_left = 1
		_place(sim, p, 1, 1)
		var ev := _steps(sim, 4, {0: Dir.RIGHT})
		check_eq(_of(ev, SimEvent.Type.LEVEL_CLEARED).size(), 1, "level %d cleared" % level)
		var bonus := _of(ev, SimEvent.Type.LEVEL_BONUS)
		check_eq(bonus.size(), 1)
		check_eq(bonus[0].c, 1000 * (level + 1))
		check_eq(sim.state.level_index, level + 1)
		check_eq(sim.state.items_left, sim.state.items_initial, "maze refilled")
		check(not sim.state.ended)
		for g in sim.state.ghosts:
			check(g.mode == GhostState.MODE_HOUSE or g.mode == GhostState.MODE_LEAVING, "ghosts back home")


func test_classic_respawn_sends_ghosts_home() -> void:
	var sim := Simulation.new(_cfg(MatchConfig.MODE_CLASSIC, 1, 4), TestMazes.arena_small())
	var p := sim.state.pacs[0]
	_steps(sim, 20)
	check(p.alive and p.lives == 3, "precondition: pac alive")
	var g := sim.state.ghosts[0]
	g.mode = GhostState.MODE_ACTIVE
	_place(sim, g, p.tx, p.ty)
	check_eq(_of(_steps(sim, 1), SimEvent.Type.PAC_DIED).size(), 1)
	check_eq(p.lives, 2)
	_steps(sim, sim.config.ruleset.pac_respawn_ticks)
	check(p.alive, "respawned")
	check_eq(g.mode != GhostState.MODE_ACTIVE, true, "ghosts reset to the house")


func test_ffa_ends_on_time_and_on_items() -> void:
	var sim := _open(2, 0)
	sim.config.ruleset.match_ticks = 10
	_steps(sim, 11)
	check(sim.state.ended)
	check_eq(sim.state.end_reason, GameMode.END_TIME)
	var sim2 := _open(1, 0)
	for i in sim2.state.items.size():
		sim2.state.items[i] = LevelData.ITEM_NONE
	sim2.state.items_left = 0
	_steps(sim2, 1)
	check_eq(sim2.state.end_reason, GameMode.END_ITEMS)


# --- ghosts phases / speeds ------------------------------------------------------

func test_scatter_chase_schedule_and_pause_while_powered() -> void:
	var cfg := _cfg(MatchConfig.MODE_ARENA_FFA, 1, 0)
	cfg.ruleset.phase_schedule = PackedInt32Array([5, 5])
	var sim := Simulation.new(cfg, TestMazes.open_arena())
	check(sim.is_scatter(), "starts in scatter")
	var ev := _of(_steps(sim, 5), SimEvent.Type.PHASE_CHANGED)
	check_eq(ev.size(), 1)
	check(not sim.is_scatter(), "then chase")
	sim.state.pacs[0].power_ticks = 50
	_steps(sim, 20)
	check_eq(sim.state.phase_index, 1, "paused while powered")
	sim.state.pacs[0].power_ticks = 0
	_steps(sim, 5)
	check_eq(sim.state.phase_index, 2, "chase forever after the schedule")
	_steps(sim, 50)
	check_eq(sim.state.phase_index, 2)


func test_ghost_slower_in_tunnel() -> void:
	var sim := Simulation.new(_cfg(MatchConfig.MODE_ARENA_FFA, 1, 1), TestMazes.arena_small())
	var g := sim.state.ghosts[0]
	g.mode = GhostState.MODE_ACTIVE
	_place(sim, g, 1, 9, Dir.LEFT, 100)
	var x0 := Movement.world_x(g)
	_steps(sim, 1)
	var moved := IntMath.pmod(x0 - Movement.world_x(g), sim.level.width * Movement.TILE)
	check_eq(moved, sim.config.ruleset.ghost_tunnel_speed)


func test_pellet_slowdown_when_enabled() -> void:
	var sim := _open(1, 0)
	sim.config.ruleset.pellet_slow = 100
	var p := sim.state.pacs[0]
	_place(sim, p, 2, 3, Dir.RIGHT, 0)
	_steps(sim, 1, {0: Dir.RIGHT})      # eats (2,3) pellet at start
	var x0 := Movement.world_x(p)
	_steps(sim, 1)
	check_eq(Movement.world_x(p) - x0, 330 - 100)


func test_spawn_shield_protects() -> void:
	var sim := _open(1, 1)
	var p := sim.state.pacs[0]
	p.shield_ticks = 10
	_place(sim, sim.state.ghosts[0], p.tx, p.ty)
	check_eq(_of(_steps(sim, 1), SimEvent.Type.PAC_DIED).size(), 0)
	check(p.alive)


# --- contested pickups -----------------------------------------------------------

func _contest(seed: int, offset: int) -> int:
	var sim := _open(2, 0, seed)
	var a := sim.state.pacs[0]
	var b := sim.state.pacs[1]
	_place(sim, a, 8, 3, Dir.RIGHT)
	_place(sim, b, 12, 3, Dir.LEFT, offset)
	var tile := sim.level.idx(10, 3)
	for t in 10:
		for e in _of(sim.step(InputFrame.new(2)), SimEvent.Type.PELLET_EATEN):
			if e.b == tile:
				return e.a
	return -1


func test_contested_pickup_nearest_wins_tie_random() -> void:
	var winners := {}
	for seed in 24:
		var w := _contest(seed, 0)
		check(w == 0 or w == 1, "exactly one pac takes the pellet")
		winners[w] = true
	check_eq(winners.size(), 2, "ties are resolved by the sim RNG, both sides win sometimes")
	for seed in 8:
		check_eq(_contest(seed, 100), 1, "nearer pac wins")


# --- crossing collisions -------------------------------------------------------

## Head-on pac vs ghost at every starting gap in 16-unit steps: the pac must
## always die (never pass through), whatever the phase of the two movements.
func test_head_on_ghost_never_passes_through() -> void:
	for gap in range(0, 4 * 1024, 16):
		var sim := _open(1, 1)
		var p := sim.state.pacs[0]
		var g := sim.state.ghosts[0]
		_place(sim, p, 3, 3, Dir.RIGHT)
		var gx := 3 + 1 + gap / 1024
		_place(sim, g, gx, 3, Dir.LEFT, 0)
		if gap % 1024 != 0:
			g.tx = gx + 1
			g.prog = 1024 - gap % 1024
		var died := false
		for t in 20:
			if _of(sim.step(InputFrame.new(1)), SimEvent.Type.PAC_DIED).size() > 0:
				died = true
				break
		check(died, "gap %d: pac passed through the ghost" % gap)
		if not died:
			return


func test_head_on_rivals_never_pass_through() -> void:
	for gap in range(0, 3 * 1024, 32):
		var sim := _open(2, 0)
		var a := sim.state.pacs[0]
		var b := sim.state.pacs[1]
		a.power_ticks = 100
		_place(sim, a, 3, 3, Dir.RIGHT)
		_place(sim, b, 4 + gap / 1024, 3, Dir.LEFT)
		if gap % 1024 != 0:
			b.tx += 1
			b.prog = 1024 - gap % 1024
		var hit := false
		for t in 20:
			var f := InputFrame.new(2)
			f.set_dir(0, Dir.RIGHT)
			f.set_dir(1, Dir.LEFT)
			if _of(sim.step(f), SimEvent.Type.PAC_EATEN_BY_PAC).size() > 0:
				hit = true
				break
		check(hit, "gap %d: rivals passed through each other" % gap)
		if not hit:
			return


# --- ruleset -----------------------------------------------------------------

func test_ruleset_bytes_roundtrip_and_mode_defaults() -> void:
	var r := Ruleset.defaults(MatchConfig.MODE_CLASSIC)
	r.phase_schedule = PackedInt32Array([1, 2, 3])
	var back := Ruleset.from_bytes(r.to_bytes())
	check(back != null)
	check_eq(back.to_bytes(), r.to_bytes())
	check_eq(back.checksum(), r.checksum())
	check(Ruleset.defaults(MatchConfig.MODE_CLASSIC).checksum() != Ruleset.defaults(MatchConfig.MODE_ARENA_FFA).checksum())
	check(Ruleset.from_bytes(PackedByteArray([9, 9])) == null, "unknown format rejected")
	check(Ruleset.from_bytes(r.to_bytes().slice(0, 20)) == null, "truncated rejected")
	var cfg := MatchConfig.new()
	cfg.mode = MatchConfig.MODE_CLASSIC
	check_eq(cfg.ruleset.spawn_shield_ticks, 0, "setting the mode applies its defaults")
