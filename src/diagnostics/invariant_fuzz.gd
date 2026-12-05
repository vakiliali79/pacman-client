class_name InvariantFuzz
extends RefCounted
## Seeded random-input fuzzer for the simulation. Each seed picks a mode,
## level, player/ghost counts, controllers and (sometimes) a perturbed
## ruleset, runs the match and checks gameplay invariants on every tick.
## Shipped in debug builds so it also runs on Android devices.
##
## Invariants (a violation names the first one broken):
##  I1  pacs are on pac-walkable, pac-reachable tiles; prog in [0, TILE)
##  I2  ghosts are on ghost-walkable tiles; hunting ghosts never inside the house
##  I3  items_left == number of items on the board; it never increases except
##      when a level is cleared; items_left <= items_initial
##  I4  each pac's score == sum of its scoring events; scores never decrease
##  I5  lives >= 0; a pac with no lives left never comes back (Classic)
##  I6  no pass-through: a pac and an ACTIVE ghost (or a powered and an
##      unprotected pac) never swap order along a corridor without a collision
##  I7  eaten ghosts reach the house, leaving ghosts get out, dead pacs respawn
##      (FFA) within bounded time
##  I8  serialize -> deserialize is exact; a cloned state stepped with the same
##      inputs gives the same hashes (sampled)
##  I9  end conditions: FFA ends at the time limit or with an empty maze;
##      Classic ends exactly when every pac is out of lives; mode 2 (timed
##      runs) ends exactly after match_ticks steps, never earlier
##  I10 replays of the run verify (sampled)
##  I11 mode 2: items_collected rises by the pellets and orbs picked up

const EATEN_LIMIT := 600
static var debug_tick := -1


static func _dump(st: SimState) -> String:
	var out := ""
	for p in st.pacs:
		out += "P%d(%d,%d p%d d%d w%d alive%s sh%d pw%d) " % [p.id, p.tx, p.ty, p.prog, p.dir, p.want, p.alive, p.shield_ticks, p.power_ticks]
	for g in st.ghosts:
		out += "G%d(%d,%d p%d d%d m%d) " % [g.id, g.tx, g.ty, g.prog, g.dir, g.mode]
	return out
const LEAVING_LIMIT := 300


## timed: Arena seeds run mode 2 (large_timed) instead of Arena FFA; the
## random draws are the same, so the default (timed = false) is unchanged.
## large: Arena seeds run mode 2 on the Large Arena map arena:large_v1
## (implies timed); again the same random draws.
static func make_case(seed: int, timed: bool = false, large: bool = false) -> Dictionary:
	var rng := DetRng.new()
	rng.reseed(seed)
	var classic := rng.range_n(3) == 0
	var level_ref: String
	var players: int
	if classic:
		players = 1 + (1 if rng.range_n(5) == 0 else 0)
		level_ref = [TestMazes.REF_ARENA_SMALL, TestMazes.REF_OPEN_ARENA][rng.range_n(2)]
	else:
		var pick := rng.range_n(3)
		level_ref = [TestMazes.REF_ARENA_8P, TestMazes.REF_ARENA_SMALL, TestMazes.REF_OPEN_ARENA][pick]
		players = 1 + rng.range_n([8, 4, 2][pick])
		if large:
			level_ref = LevelCatalog.ARENA_LARGE
	var cfg := MatchConfig.new()
	cfg.mode = MatchConfig.MODE_CLASSIC if classic else (MatchConfig.MODE_ARENA_TIMED if timed or large else MatchConfig.MODE_ARENA_FFA)
	cfg.seed = (seed * 2654435761) & 0x7FFFFFFFFFFF
	cfg.player_count = players
	cfg.ghost_count = rng.range_n(9)
	var tuned := rng.range_n(3) == 0
	if tuned:
		var r := cfg.ruleset
		r.pac_speed = 200 + rng.range_n(281)
		r.ghost_speed = 150 + rng.range_n(331)
		r.ghost_fright_speed = 100 + rng.range_n(201)
		r.corner_window = rng.range_n(400)
		r.pellet_slow = rng.range_n(3) * 60
		r.fright_ticks = 20 + rng.range_n(300)
		r.pac_respawn_ticks = 1 + rng.range_n(120)
		r.spawn_shield_ticks = rng.range_n(90)
		r.ghost_release_step = rng.range_n(200)
		r.phase_schedule = PackedInt32Array([1 + rng.range_n(200), 1 + rng.range_n(300), 1 + rng.range_n(200)])
		r.match_ticks = 300 + rng.range_n(3000)
	var kinds: Array[int] = []
	for i in players:
		kinds.append(rng.range_n(4))   # 0 scripted, 1 bot, 2 masher, 3 idle
	var sparse := classic and rng.range_n(4) == 0
	if sparse:
		kinds[0] = 1                   # a pellet-seeking bot, so levels get cleared
	var case := {
		"seed": seed, "cfg": cfg, "level_ref": level_ref, "kinds": kinds,
		"ticks": 300 + rng.range_n(600),
		"sparse_items": sparse,   # reach level clears
		"check_clone": rng.range_n(5) == 0,
		"check_replay": rng.range_n(10) == 0,
		"tuned": tuned,
		"rng": rng,
	}
	# Phase 4: v4 Arena seeds cover every ghost tier (drawn last, so the
	# cases above stay as they were)
	if cfg.ruleset.ghost_tier >= 0:
		cfg.ruleset.ghost_tier = rng.range_n(3)
	return case


## Runs one seed. Returns {"seed", "ok", "violation", "ticks", "events", ...}.
static func run_seed(seed: int, timed: bool = false, large: bool = false) -> Dictionary:
	var c := make_case(seed, timed, large)
	var cfg: MatchConfig = c["cfg"]
	var rng: DetRng = c["rng"]
	var lvl := LevelCatalog.first_level(c["level_ref"])
	var sim := Simulation.new(cfg, lvl)
	var n := cfg.player_count
	if c["sparse_items"]:
		var keep := 2 + rng.range_n(8)
		var open: Array[int] = []
		for i in sim.state.items.size():
			if sim.state.items[i] != LevelData.ITEM_NONE:
				open.append(i)
		while open.size() > keep:
			var j := rng.range_n(open.size())
			sim.state.items[open[j]] = LevelData.ITEM_NONE
			open.remove_at(j)
		sim.state.items_left = open.size()
		sim.state.items_initial = open.size()
	var ctrls: Array[Controller] = []
	for i in n:
		match c["kinds"][i]:
			0: ctrls.append(ScriptedController.new(seed * 7 + i))
			1:
				# v4 Arena: every other bot is a UtilityBot of some skill and style
				if cfg.ruleset.ghost_tier >= 0 and (seed + i) % 2 == 1:
					ctrls.append(UtilityBot.with_profile((seed + i) % 4, i % 4, seed + i))
				else:
					ctrls.append(SimpleBot.new())
			_: ctrls.append(Controller.new())
	var replay := Replay.new()
	var check_replay: bool = c["check_replay"] and not c["sparse_items"]
	if check_replay:
		replay.begin(sim, c["level_ref"])
	var sums := PackedInt64Array()
	sums.resize(n)
	var last_scores := PackedInt64Array()
	last_scores.resize(n)
	var eaten_for := PackedInt32Array()
	eaten_for.resize(cfg.ghost_count)
	var leaving_for := PackedInt32Array()
	leaving_for.resize(cfg.ghost_count)
	var dead_for := PackedInt32Array()
	dead_for.resize(n)
	var events_total := 0
	var levels_cleared := 0
	var ticks: int = c["ticks"]
	var clone_at := rng.range_n(ticks) if c["check_clone"] else -1
	var shadow: Simulation = null
	for t in ticks:
		if sim.state.ended:
			break
		var f := InputFrame.new(n)
		for i in n:
			var kind: int = c["kinds"][i]
			if kind == 2:
				f.set_dir(i, 1 + rng.range_n(4) if rng.range_n(3) > 0 else Dir.NONE)
			elif kind != 3:
				f.set_dir(i, ctrls[i].decide(sim, i))
		if t == clone_at:
			shadow = Simulation.new(cfg, lvl)
			shadow.restore(sim.state.serialize())
		var before := sim.state.clone()
		var items_before := sim.state.items_left
		if check_replay:
			replay.record(sim.state.tick, f)
		var ev := sim.step(f)
		if check_replay:
			replay.after_step(sim)
		events_total += ev.size()
		var cleared := false
		var died := {}
		var ghost_eaten := {}
		var rival_victims := {}
		var respawned := {}
		for e in ev:
			if e.type in SimEvent.SCORING:
				sums[e.a] += e.c
			match e.type:
				SimEvent.Type.LEVEL_CLEARED:
					cleared = true
					levels_cleared += 1
				SimEvent.Type.PAC_DIED:
					died[e.a] = true
				SimEvent.Type.GHOST_EATEN:
					ghost_eaten[e.b] = true
				SimEvent.Type.PAC_EATEN_BY_PAC:
					rival_victims[e.b] = true
				SimEvent.Type.PAC_RESPAWNED:
					respawned[e.a] = true
		if debug_tick >= 0 and sim.state.tick >= debug_tick - 1:
			print("tick ", sim.state.tick, " before: ", _dump(before), "\n  after: ", _dump(sim.state), "\n  events: ", ev.map(func(e: SimEvent) -> String: return "%d(%d,%d,%d)" % [e.type, e.a, e.b, e.c]))
		if shadow != null:
			shadow.step(f)
			if shadow.state.hash_hex() != sim.state.hash_hex():
				return _fail(seed, "I8 restored copy diverged", sim.state.tick)
		var v := _check_tick(sim, before, items_before, cleared, died, ghost_eaten, rival_victims, sums, last_scores)
		if v != "":
			return _fail(seed, v, sim.state.tick)
		if cfg.mode == MatchConfig.MODE_ARENA_TIMED:
			v = _check_items_collected(sim, before, ev)
			if v != "":
				return _fail(seed, v, sim.state.tick)
		for g in sim.state.ghosts:
			eaten_for[g.id] = eaten_for[g.id] + 1 if g.mode == GhostState.MODE_EATEN else 0
			leaving_for[g.id] = leaving_for[g.id] + 1 if g.mode == GhostState.MODE_LEAVING else 0
			if eaten_for[g.id] > EATEN_LIMIT:
				return _fail(seed, "I7 ghost %d stuck as eyes" % g.id, sim.state.tick)
			if leaving_for[g.id] > LEAVING_LIMIT:
				return _fail(seed, "I7 ghost %d cannot leave the house" % g.id, sim.state.tick)
		for p in sim.state.pacs:
			dead_for[p.id] = dead_for[p.id] + 1 if not p.alive and not respawned.has(p.id) else 0
			if cfg.mode != MatchConfig.MODE_CLASSIC and dead_for[p.id] > cfg.ruleset.pac_respawn_ticks + 1:
				return _fail(seed, "I7 pac %d never respawned" % p.id, sim.state.tick)
		if sim.state.tick % 50 == 0:
			var bytes := sim.state.serialize()
			if SimState.deserialize(bytes).serialize() != bytes:
				return _fail(seed, "I8 serialize round trip", sim.state.tick)
	if check_replay:
		replay.finish(sim)
		var res := ReplayVerifier.new()
		res.require_default_ruleset = false
		var out := res.verify(replay.to_bytes())
		if not out["ok"]:
			return _fail(seed, "I10 replay did not verify: %s" % out["error"], sim.state.tick)
	return {"seed": seed, "ok": true, "violation": "", "ticks": sim.state.tick, "events": events_total,
		"levels_cleared": levels_cleared, "mode": cfg.mode, "players": n, "ghosts": cfg.ghost_count,
		"level": c["level_ref"], "tuned": c["tuned"], "ended": sim.state.ended}


## I11 (mode 2): items_collected rises by exactly the pellets and power orbs
## each pac picked up this tick (not the fruit, ghosts or rivals).
static func _check_items_collected(sim: Simulation, before: SimState, ev: Array[SimEvent]) -> String:
	var got := sim.state.items_collected
	if got.size() != sim.state.pacs.size():
		return "I11 items_collected size %d" % got.size()
	var picked := PackedInt32Array()
	picked.resize(got.size())
	for e in ev:
		if e.type == SimEvent.Type.PELLET_EATEN or e.type == SimEvent.Type.POWER_EATEN:
			picked[e.a] += 1
	for i in got.size():
		if got[i] - before.items_collected[i] != picked[i]:
			return "I11 pac %d items_collected %d -> %d, picked %d" % [i, before.items_collected[i], got[i], picked[i]]
	return ""


static func _fail(seed: int, msg: String, tick: int) -> Dictionary:
	return {"seed": seed, "ok": false, "violation": msg, "tick": tick}


static func _check_tick(sim: Simulation, before: SimState, items_before: int, cleared: bool,
		died: Dictionary, ghost_eaten: Dictionary, rival_victims: Dictionary,
		sums: PackedInt64Array, last_scores: PackedInt64Array) -> String:
	var lvl := sim.level
	var st := sim.state
	var r := sim.config.ruleset
	# I1 / I5 / I4
	for p in st.pacs:
		if p.prog < 0 or p.prog >= Movement.TILE:
			return "I1 pac %d prog %d" % [p.id, p.prog]
		if p.alive:
			if not lvl.is_open(p.tx, p.ty) or lvl.pac_reachable[lvl.idx(p.tx, p.ty)] == 0:
				return "I1 pac %d on a non-walkable tile" % p.id
			if p.prog > 0 and not lvl.is_open(p.tx + Dir.DX[p.dir], p.ty + Dir.DY[p.dir]):
				return "I1 pac %d moving into a wall" % p.id
		if p.lives < 0:
			return "I5 pac %d lives %d" % [p.id, p.lives]
		if sim.config.mode == MatchConfig.MODE_CLASSIC and p.alive and not before.pacs[p.id].alive and before.pacs[p.id].lives <= 0:
			return "I5 pac %d came back without lives" % p.id
		if p.score != sums[p.id]:
			return "I4 pac %d score %d != events %d" % [p.id, p.score, sums[p.id]]
		if p.score < last_scores[p.id]:
			return "I4 pac %d score decreased" % p.id
		last_scores[p.id] = p.score
	# I2
	for g in st.ghosts:
		if g.prog < 0 or g.prog >= Movement.TILE:
			return "I2 ghost %d prog %d" % [g.id, g.prog]
		if not lvl.is_ghost_open(g.tx, g.ty):
			return "I2 ghost %d inside a wall" % g.id
		if g.prog > 0 and not lvl.is_ghost_open(g.tx + Dir.DX[g.dir], g.ty + Dir.DY[g.dir]):
			return "I2 ghost %d moving into a wall" % g.id
		if g.is_hunting_ground() and (lvl.tiles[lvl.idx(g.tx, g.ty)] != LevelData.PATH or lvl.pac_reachable[lvl.idx(g.tx, g.ty)] == 0):
			return "I2 hunting ghost %d inside the house" % g.id
	# I3
	var count := 0
	for v in st.items:
		if v != LevelData.ITEM_NONE:
			count += 1
	if count != st.items_left:
		return "I3 items_left %d != %d on board" % [st.items_left, count]
	if st.items_left > items_before and not cleared:
		return "I3 items increased without a level clear"
	if st.items_left > st.items_initial:
		return "I3 items_left > items_initial"
	# I6 pass-through (a level clear teleports everyone: nothing to compare)
	if not cleared:
		var v := _check_crossings(sim, before, died, ghost_eaten, rival_victims)
		if v != "":
			return v
	# I9
	if sim.config.mode == MatchConfig.MODE_ARENA_TIMED:
		# I9 mode 2: ends exactly when match_ticks steps have run, never earlier
		# (an empty maze does not end it)
		if st.ended != (st.tick >= r.match_ticks):
			return "I9 timed: ended=%s at tick %d (match_ticks %d)" % [st.ended, st.tick, r.match_ticks]
		if st.ended and (st.tick != r.match_ticks or st.end_reason != GameMode.END_TIME):
			return "I9 timed: ended at %d reason %d" % [st.tick, st.end_reason]
	elif st.ended:
		if sim.config.mode == MatchConfig.MODE_ARENA_FFA:
			if not (st.items_left == 0 or st.tick >= r.match_ticks):
				return "I9 FFA ended early"
		else:
			for p in st.pacs:
				if p.alive or p.lives > 0:
					return "I9 Classic ended with lives left"
	else:
		if sim.config.mode == MatchConfig.MODE_ARENA_FFA and (st.items_left == 0 or st.tick > r.match_ticks):
			return "I9 FFA did not end"
		if sim.config.mode == MatchConfig.MODE_CLASSIC:
			var any := false
			for p in st.pacs:
				any = any or p.alive or p.lives > 0
			if not any:
				return "I9 Classic did not end"
	if st.phase_index > r.phase_schedule.size():
		return "I2 phase index out of range"
	return ""


## Signed minimal offset b - a along an axis of `size` units.
static func _offset(a: int, b: int, size: int) -> int:
	var d := IntMath.pmod(b - a, size)
	return d - size if d * 2 > size else d


static func _check_crossings(sim: Simulation, before: SimState, died: Dictionary, ghost_eaten: Dictionary, rival_victims: Dictionary) -> String:
	var st := sim.state
	var w := sim.level.width * Movement.TILE
	var h := sim.level.height * Movement.TILE
	for p in st.pacs:
		var p0 := before.pacs[p.id]
		if not p0.alive:
			continue
		for g in st.ghosts:
			var g0 := before.ghosts[g.id]
			# the mode that counts is the one at collision time (= after the tick:
			# pickups may frighten ghosts earlier in the same tick)
			if g0.mode != GhostState.MODE_ACTIVE or g.mode != GhostState.MODE_ACTIVE:
				continue
			if p0.shield_ticks > 1 or p0.power_ticks > 1 or p.power_ticks > 0 or died.has(p.id) or ghost_eaten.has(g.id):
				continue
			if _crossed(p0, p, g0, g, w, h):
				return "I6 pac %d passed through ghost %d" % [p.id, g.id]
	for a in st.pacs:
		for b in st.pacs:
			if b.id <= a.id:
				continue
			var a0 := before.pacs[a.id]
			var b0 := before.pacs[b.id]
			if not a0.alive or not b0.alive:
				continue
			var hunter_a := a0.power_ticks > 1 and b0.power_ticks == 0 and b0.shield_ticks <= 1
			var hunter_b := b0.power_ticks > 1 and a0.power_ticks == 0 and a0.shield_ticks <= 1
			if not (hunter_a or hunter_b) or rival_victims.has(a.id) or rival_victims.has(b.id):
				continue
			if died.has(a.id) or died.has(b.id):
				continue
			if _crossed(a0, a, b0, b, w, h):
				return "I6 pacs %d and %d passed through each other" % [a.id, b.id]
	return ""


## True if two actors on the same row (or column) before and after the tick
## swapped order along it (within a 3-tile window).
static func _crossed(a0: ActorState, a1: ActorState, b0: ActorState, b1: ActorState, w: int, h: int) -> bool:
	var ax0 := Movement.world_x(a0); var ay0 := Movement.world_y(a0)
	var ax1 := Movement.world_x(a1); var ay1 := Movement.world_y(a1)
	var bx0 := Movement.world_x(b0); var by0 := Movement.world_y(b0)
	var bx1 := Movement.world_x(b1); var by1 := Movement.world_y(b1)
	if ay0 == by0 and ay1 == by1 and ay0 == ay1:
		var d0 := _offset(ax0, bx0, w)
		var d1 := _offset(ax1, bx1, w)
		return absi(d0) < 3 * Movement.TILE and absi(d1) < 3 * Movement.TILE and d0 * d1 < 0
	if ax0 == bx0 and ax1 == bx1 and ax0 == ax1:
		var d0 := _offset(ay0, by0, h)
		var d1 := _offset(ay1, by1, h)
		return absi(d0) < 3 * Movement.TILE and absi(d1) < 3 * Movement.TILE and d0 * d1 < 0
	return false
