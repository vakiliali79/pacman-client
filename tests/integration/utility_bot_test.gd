extends TestCase
## Phase 4.5: UtilityBot and BotProfile. Scenario tests (flee, power play,
## pincer avoidance, hunting, rival fear) and full matches (no stuck pacs or
## NPCs, deterministic, replays verify). SimpleBot stays the reference bot.

const SKILLS: Array[int] = [BotProfile.Skill.EASY, BotProfile.Skill.NORMAL, BotProfile.Skill.HARD, BotProfile.Skill.EXPERT]


static func _sim(players: int = 2) -> Simulation:
	var cfg := MatchConfig.new()
	cfg.mode = MatchConfig.MODE_ARENA_TIMED
	cfg.seed = 4500
	cfg.player_count = players
	var sim := Simulation.new(cfg, LevelCatalog.first_level(LevelCatalog.ARENA_LARGE))
	for p in sim.state.pacs:
		p.shield_ticks = 0
	for g in sim.state.ghosts:
		g.mode = GhostState.MODE_HOUSE
	return sim


static func _walk(lvl: LevelData) -> PackedInt32Array:
	var out := PackedInt32Array()
	for t in lvl.width * lvl.height:
		if lvl.is_walkable_tile(t):
			out.append(t)
	return out


static func _put(lvl: LevelData, a: ActorState, t: int, dir: int = Dir.NONE) -> void:
	Movement.place_at(a, lvl, t)
	a.dir = dir


static func _next(lvl: LevelData, t: int, d: int) -> int:
	return lvl.idx(t % lvl.width + Dir.DX[d], t / lvl.width + Dir.DY[d])


## A ghost (path distance) tile `k` steps along direction `d` from `t`.
static func _along(lvl: LevelData, t: int, d: int, k: int) -> int:
	var jg := JunctionGraph.of(lvl)
	var w := jg.walk(lvl, t, d)
	if w[1] < k:
		return -1
	var cur := t
	var dir := d
	for i in k:
		cur = _next(lvl, cur, dir)
		for e in Dir.ORDER:
			if e != Dir.opposite(dir) and lvl.pac_dirs[cur] & (1 << e) != 0:
				dir = e
				break
	return cur


func test_profiles() -> void:
	var prev: BotProfile = null
	for s in SKILLS:
		var p := BotProfile.make(s)
		if prev != null:
			check(p.lookahead >= prev.lookahead, "%s sees at least as far" % p.label())
			check(p.mistake_pct <= prev.mistake_pct, "%s errs less" % p.label())
		prev = p
	check(BotProfile.make(BotProfile.Skill.EXPERT).hunt_rivals and not BotProfile.make(BotProfile.Skill.EASY).hunts, "Expert hunts rivals; Easy never hunts")
	var hard := BotProfile.make(BotProfile.Skill.HARD)
	var expert := BotProfile.make(BotProfile.Skill.EXPERT)
	check(expert.chains and not hard.chains and expert.orb_control > hard.orb_control and expert.margin < hard.margin,
			"Expert: chain hunting, stronger orb control, tighter margin than Hard")
	check(BotProfile.make(BotProfile.Skill.NORMAL, BotProfile.Style.COWARD).margin > BotProfile.make(BotProfile.Skill.NORMAL).margin, "Coward keeps more distance")
	check(BotProfile.make(BotProfile.Skill.NORMAL, BotProfile.Style.PREDATOR).w_hunt > BotProfile.make(BotProfile.Skill.NORMAL).w_hunt, "Predator values prey")
	check(BotProfile.make(BotProfile.Skill.NORMAL, BotProfile.Style.GLUTTON).w_pellet > BotProfile.make(BotProfile.Skill.NORMAL).w_pellet, "Glutton values pellets")
	check_eq(BotProfile.for_difficulty(Difficulty.HARD).skill, BotProfile.Skill.HARD)


## At junctions with a ghost coming down one exit, no profile above Easy
## takes that exit (and none walks into the ghost).
func test_flee_and_pincer_avoidance() -> void:
	var sim := _sim()
	var lvl := sim.level
	var p := sim.state.pacs[0]
	sim.state.pacs[1].alive = false
	var g := sim.state.ghosts[0]
	var g2 := sim.state.ghosts[1]
	var jg := JunctionGraph.of(lvl)
	var cases := 0
	for j in jg.junctions:
		for d in Dir.ORDER:
			var gt := _along(lvl, j, d, 3)
			if gt < 0 or cases >= 40:
				continue
			for s in [BotProfile.Skill.NORMAL, BotProfile.Skill.HARD, BotProfile.Skill.EXPERT]:
				var bot := UtilityBot.with_profile(s, BotProfile.Style.BALANCED, 7)
				bot.profile.mistake_pct = 0
				_put(lvl, p, j)
				_put(lvl, g, gt, Dir.opposite(d))
				g.mode = GhostState.MODE_ACTIVE
				var dir := bot.decide(sim, 0)
				check(dir != d, "%s at %d: not into the ghost's corridor" % [bot.profile.label(), j])
				# pincer: a second ghost on another exit; still neither
				var d2 := -1
				for e in Dir.ORDER:
					if e != d and lvl.pac_dirs[j] & (1 << e) != 0 and _along(lvl, j, e, 3) >= 0:
						d2 = e
						break
				if d2 >= 0 and JunctionGraph.exits(lvl, j) >= 3:
					_put(lvl, g2, _along(lvl, j, d2, 3), Dir.opposite(d2))
					g2.mode = GhostState.MODE_ACTIVE
					var bot2 := UtilityBot.with_profile(s, BotProfile.Style.BALANCED, 7)
					bot2.profile.mistake_pct = 0
					var dir2 := bot2.decide(sim, 0)
					check(dir2 != d and dir2 != d2, "%s at %d: escapes the pincer" % [bot2.profile.label(), j])
					g2.mode = GhostState.MODE_HOUSE
			cases += 1
	check(cases >= 20, "cases (%d)" % cases)


## Power play: with a ghost near, Hard and Expert go for a reachable orb.
func test_power_play() -> void:
	var sim := _sim()
	var lvl := sim.level
	var p := sim.state.pacs[0]
	sim.state.pacs[1].alive = false
	var g := sim.state.ghosts[0]
	var orb := -1
	for t in sim.state.items.size():
		if sim.state.items[t] == LevelData.ITEM_POWER:
			orb = t
			break
	var fo := DistanceField.from(lvl, orb)
	var done := 0
	for pt in _walk(lvl):
		if fo[pt] != 4 or done >= 4:
			continue
		var fp := DistanceField.from(lvl, pt)
		var gt := -1
		for w in _walk(lvl):
			if fp[w] == 6 and fo[w] >= 10:
				gt = w
				break
		if gt < 0:
			continue
		for s in [BotProfile.Skill.HARD, BotProfile.Skill.EXPERT]:
			var bot := UtilityBot.with_profile(s, BotProfile.Style.BALANCED, 3)
			_put(lvl, p, pt)
			_put(lvl, g, gt)
			g.mode = GhostState.MODE_ACTIVE
			var dir := bot.decide(sim, 0)
			check_eq(UtilityBot.MODE_NAMES[bot.mode], "Power", "%s: goes for the orb" % bot.profile.label())
			check_eq(fo[_next(lvl, pt, dir)], 3, "%s: towards the orb" % bot.profile.label())
		done += 1
	check(done >= 2, "orb cases (%d)" % done)


## Charged (v4 Arena): any active ghost is prey; the bot closes in.
func test_hunts_while_charged() -> void:
	var sim := _sim()
	var lvl := sim.level
	var p := sim.state.pacs[0]
	sim.state.pacs[1].alive = false
	var g := sim.state.ghosts[0]
	var walk := _walk(lvl)
	var done := 0
	for pt in walk:
		if done >= 6 or JunctionGraph.exits(lvl, pt) < 3:
			continue
		var fp := DistanceField.from(lvl, pt)
		var gt := -1
		for w in walk:
			if fp[w] == 5:
				gt = w
				break
		for s in [BotProfile.Skill.NORMAL, BotProfile.Skill.EXPERT]:
			var bot := UtilityBot.with_profile(s, BotProfile.Style.BALANCED, 3)
			bot.profile.mistake_pct = 0
			_put(lvl, p, pt)
			p.power_ticks = 140
			_put(lvl, g, gt)
			g.mode = GhostState.MODE_ACTIVE
			var dir := bot.decide(sim, 0)
			check_eq(UtilityBot.MODE_NAMES[bot.mode], "Hunt", "%s hunts" % bot.profile.label())
			check_eq(DistanceField.from(lvl, gt)[_next(lvl, pt, dir)], 4, "%s closes in" % bot.profile.label())
		done += 1
	check(done >= 3)


## A Charged rival is a threat to an uncharged pac (Normal and up).
func test_fears_charged_rivals() -> void:
	var sim := _sim()
	var lvl := sim.level
	var p := sim.state.pacs[0]
	var r := sim.state.pacs[1]
	var jg := JunctionGraph.of(lvl)
	var cases := 0
	for j in jg.junctions:
		for d in Dir.ORDER:
			var rt := _along(lvl, j, d, 2)
			if rt < 0 or cases >= 20:
				continue
			var bot := UtilityBot.with_profile(BotProfile.Skill.HARD, BotProfile.Style.BALANCED, 5)
			_put(lvl, p, j)
			_put(lvl, r, rt, Dir.opposite(d))
			r.power_ticks = 120
			check(bot.decide(sim, 0) != d, "not towards the Charged rival at %d" % j)
			cases += 1
	check(cases >= 10)


## Full 8-bot matches with mixed profiles: no stuck pac or NPC, every bot
## scores, the run is deterministic and its replay verifies.
func test_full_matches_mixed_profiles() -> void:
	for spec in [[MatchConfig.MODE_ARENA_TIMED, LevelCatalog.ARENA_LARGE, Difficulty.HARD, 5400], [MatchConfig.MODE_ARENA_FFA, TestMazes.REF_ARENA_8P, Difficulty.NORMAL, 5400]]:
		var hashes: Array[String] = []
		for run in 2:
			var cfg := MatchConfig.new()
			cfg.mode = spec[0]
			cfg.seed = 4510
			cfg.player_count = 8
			cfg.ruleset = Difficulty.ruleset(cfg.mode, spec[2])
			var sim := LevelCatalog.new_simulation(cfg, spec[1])
			var bots: Array[UtilityBot] = []
			for i in 8:
				bots.append(UtilityBot.with_profile(i % 4, (i / 2) % 4, cfg.seed * 31 + i))
			var mon := NavMonitor.new("utility")
			var rp := Replay.new()
			rp.begin(sim, spec[1])
			for t in spec[3]:
				var f := InputFrame.new(8)
				for i in 8:
					f.set_dir(i, bots[i].decide(sim, i))
				rp.record(sim.state.tick, f)
				sim.step(f)
				rp.after_step(sim)
				mon.observe(sim)
				if sim.state.ended:
					break
			rp.finish(sim)
			hashes.append(sim.state.hash_hex())
			if run == 1:
				continue
			var label := "mode %d" % spec[0]
			check_eq(mon.total(), 0, "%s: no frozen / circling / housed actor: %s" % [label, mon.samples])
			var stuck := 0
			for b in bots:
				stuck += b.stuck_detected
			print("    %s: %d ticks, stuck recoveries %d, scores %s" % [label, sim.state.tick, stuck, str(sim.state.pacs.map(func(q: PacState) -> int: return q.score))])
			for q in sim.state.pacs:
				check(q.score > 0, "%s: slot %d scored" % [label, q.id])
			var v := ReplayVerifier.new()
			v.allowed_difficulties = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]
			check(v.verify(rp.to_bytes())["ok"], "%s: replay verifies" % label)
		check_eq(hashes[0], hashes[1], "deterministic (mode %d)" % spec[0])
