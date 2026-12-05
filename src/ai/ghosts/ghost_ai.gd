class_name GhostAI
## Version 4 ghost AI for the Arena modes (docs/phase4-plan.md, P1-P3).
## Classic and versions 2/3 never come here (Simulation.ghost_tier < 0 ->
## GhostBrain). Deterministic: only simulation state, the static maze and the
## simulation RNG; decisions at tile centres, ghosts in id order.
##
## Tiers (Ruleset.ghost_tier, by difficulty):
## * 0 Easy: the legacy simple brain (straight-line steering, nearest pac).
## * 1 Normal: shortest-path steering (DistanceField) towards a personality
##   target on the hunted pac. During scatter a ghost still goes for a
##   huntable pac within SCATTER_NEAR tiles (path steering really reaches
##   the corners, so a pure scatter would leave the maze empty of ghosts).
## * 2 Hard: tier 1 + coordinated cut-offs: when two or more ghosts hunt the
##   same pac (pairs are not penalised by the spread cost here), the one
##   closest to it chases it; the others take distinct junctions near the
##   pac, away from the chaser, that they reach before the pac (pincer_tile).
##   Re-planned at every decision; no extra state.
##
## Multiplayer targeting (tiers 1-2): the hunted pac is chosen by utility
## (-path distance, + the score leader, - other ghosts already on it) and
## kept for LOCK_TICKS, then only dropped for a clearly better one
## (SWITCH_MARGIN). Stored in SimState.ghost_target / ghost_lock_until.
##
## Relative fright (P3, every tier): there is no global frightened mode in
## the v4 Arena modes. A ghost flees only from Charged pacs (power_ticks > 0)
## within FLEE_RADIUS path tiles and keeps hunting the others. The simulation
## moves a fleeing ghost at fright speed and lets a Charged pac eat any
## ACTIVE ghost it touches.

enum { STALKER, AMBUSHER, FLANKER, DRIFTER }
const NAMES: Array[String] = ["Stalker", "Ambusher", "Flanker", "Drifter"]

const AMBUSH_AHEAD := 4   ## Ambusher: tiles ahead of the pac
const FLANK_PIVOT := 2    ## Flanker: pivot ahead of the pac, reflected from the Stalker
const SCATTER_NEAR := 6  ## scatter: still hunt a pac this close (path tiles)
const SCATTER_NEAR_T2 := 12  ## tier 2 keeps up a hunt over a longer range
const FLEE_RADIUS := 8    ## flee Charged pacs within this path distance
const PINCER_TEAM := 3   ## tier 2: hunters on one pac before the spread cost applies
const CUT_RANGE := 10     ## tier 2: cut-off junctions within this distance of the pac
const LOCK_TICKS := 90    ## target lock: 3 s
const SWITCH_MARGIN := 4  ## utility (tiles) a new target needs after the lock
const W_LEADER := 3       ## utility bonus for the score leader
const W_SPREAD := 6       ## utility cost per other ghost hunting the same pac
const NO_TARGET := 255


static func personality(g: GhostState) -> int:
	return g.id % 4


static func choose_dir(sim: Simulation, g: GhostState) -> int:
	var lvl := sim.level
	var here := lvl.idx(g.tx, g.ty)
	var mask := lvl.pac_dirs[here]
	var back := Dir.opposite(g.dir)
	var options: Array[int] = []
	for d in Dir.ORDER:
		if d != back and mask & (1 << d) != 0:
			options.append(d)
	if options.is_empty():
		return back if back != Dir.NONE and mask & (1 << back) != 0 else Dir.NONE
	if options.size() == 1:
		return options[0]
	var threat := charged_threat(sim, here)
	if threat != null:
		if sim.ghost_tier == 0:   # the legacy frightened wander
			return options[sim.state.rng.range_n(options.size())]
		return step_towards(lvl, here, options, DistanceField.from(lvl, lvl.idx(threat.tx, threat.ty)), true)
	if sim.ghost_tier == 0:
		return GhostBrain.choose_dir(sim, g)
	var goal := -1
	if sim.is_scatter() and not _huntable_within(sim, here, SCATTER_NEAR_T2 if sim.ghost_tier >= 2 else SCATTER_NEAR):
		goal = scatter_tile(lvl, g)
	else:
		var p := select_target(sim, g, here)
		if p == null:
			return options[sim.state.rng.range_n(options.size())]
		if sim.ghost_tier >= 2:
			goal = pincer_tile(sim, g, p)
		if goal < 0:
			goal = chase_tile(sim, g, p, here)
	return step_towards(lvl, here, options, DistanceField.from(lvl, goal), false)


## The option whose next tile is nearest to (or, `away`, farthest from) the
## field's source; ties keep Dir.ORDER.
static func step_towards(lvl: LevelData, here: int, options: Array[int], field: PackedInt32Array, away: bool) -> int:
	var best := options[0]
	var best_v := -1 if away else 0x7FFFFFFF
	var w := lvl.width
	for d in options:
		var v := field[lvl.idx(here % w + Dir.DX[d], here / w + Dir.DY[d])]
		if (away and v > best_v) or (not away and v < best_v):
			best_v = v
			best = d
	return best


## Scatter corner (by ghost id, as the legacy brain), snapped to the nearest
## walkable tile.
static func scatter_tile(lvl: LevelData, g: GhostState) -> int:
	var corner := g.id % 4
	var key := "corner_%d" % corner
	if not lvl.ai_cache.has(key):
		var x := lvl.width - 1 if corner == 0 or corner == 2 else 0
		var y := 0 if corner < 2 else lvl.height - 1
		lvl.ai_cache[key] = DistanceField.nearest_walkable(lvl, x, y)
	return lvl.ai_cache[key]


## The nearest Charged pac within FLEE_RADIUS path tiles of `tile` (lowest
## slot on ties), or null.
static func charged_threat(sim: Simulation, tile: int) -> PacState:
	var best: PacState = null
	var best_d := FLEE_RADIUS + 1
	for p in sim.state.pacs:
		if not p.alive or p.power_ticks <= 0:
			continue
		var d := DistanceField.from(sim.level, sim.level.idx(p.tx, p.ty))[tile]
		if d < best_d:
			best_d = d
			best = p
	return best


## Utility target selection with hysteresis (tiers 1-2). Charged and dead
## pacs are never hunted; null when nobody can be.
static func select_target(sim: Simulation, g: GhostState, here: int) -> PacState:
	var st := sim.state
	var lvl := sim.level
	var top := -1
	for p in st.pacs:
		if p.alive and p.score > top:
			top = p.score
	var cur := int(st.ghost_target[g.id])
	var best: PacState = null
	var best_u := 0
	var cur_ok := false
	var cur_u := 0
	for p in st.pacs:
		if not p.alive or p.power_ticks > 0:
			continue
		var dist := DistanceField.from(lvl, lvl.idx(p.tx, p.ty))[here]
		if dist >= DistanceField.FAR:
			continue
		var crowd := hunters(sim, p.id, g.id)
		if sim.ghost_tier >= 2:
			crowd = maxi(0, crowd - PINCER_TEAM + 1)   # the pincer team is not crowding
		var u := -dist + (W_LEADER if p.score == top else 0) - W_SPREAD * crowd
		if best == null or u > best_u:
			best_u = u
			best = p
		if p.id == cur:
			cur_ok = true
			cur_u = u
	if best == null:
		st.ghost_target[g.id] = NO_TARGET
		return null
	if cur_ok and (st.tick < st.ghost_lock_until[g.id] or best_u < cur_u + SWITCH_MARGIN):
		return st.pacs[cur]
	if best.id != cur:
		st.ghost_target[g.id] = best.id
		st.ghost_lock_until[g.id] = st.tick + LOCK_TICKS
	return best


## Other ACTIVE ghosts whose current target is pac `slot`.
static func hunters(sim: Simulation, slot: int, except: int) -> int:
	var n := 0
	for o in sim.state.ghosts:
		if o.id != except and o.mode == GhostState.MODE_ACTIVE and int(sim.state.ghost_target[o.id]) == slot:
			n += 1
	return n


## Personality target on pac `p` (a walkable tile index).
static func chase_tile(sim: Simulation, g: GhostState, p: PacState, here: int) -> int:
	var lvl := sim.level
	var pt := lvl.idx(p.tx, p.ty)
	match personality(g):
		AMBUSHER:
			if p.dir != Dir.NONE:
				var t := DistanceField.nearest_walkable(lvl, p.tx + Dir.DX[p.dir] * AMBUSH_AHEAD, p.ty + Dir.DY[p.dir] * AMBUSH_AHEAD)
				if t >= 0:
					return t
		FLANKER:
			var ref := _flank_reference(sim, g, p.id)
			if ref != null:
				var px := p.tx + (Dir.DX[p.dir] * FLANK_PIVOT if p.dir != Dir.NONE else 0)
				var py := p.ty + (Dir.DY[p.dir] * FLANK_PIVOT if p.dir != Dir.NONE else 0)
				var t := DistanceField.nearest_walkable(lvl, 2 * px - ref.tx, 2 * py - ref.ty)
				if t >= 0:
					return t
		DRIFTER:
			# closes the corridor behind the pac when it gets there first
			if p.dir != Dir.NONE:
				var e := JunctionGraph.of(lvl).walk(lvl, pt, Dir.opposite(p.dir))[0]
				if e != pt and DistanceField.from(lvl, e)[here] < DistanceField.from(lvl, pt)[here]:
					return e
	return pt


## True when an alive, uncharged pac is within `radius` path tiles.
static func _huntable_within(sim: Simulation, tile: int, radius: int) -> bool:
	for q in sim.state.pacs:
		if q.alive and q.power_ticks == 0 and DistanceField.from(sim.level, sim.level.idx(q.tx, q.ty))[tile] <= radius:
			return true
	return false


## The Flanker's reference ghost: the lowest-id active Stalker hunting the
## same pac, else the lowest-id other active ghost; null if alone.
static func _flank_reference(sim: Simulation, g: GhostState, slot: int) -> GhostState:
	var fallback: GhostState = null
	for o in sim.state.ghosts:
		if o.id == g.id or o.mode != GhostState.MODE_ACTIVE:
			continue
		if personality(o) == STALKER and int(sim.state.ghost_target[o.id]) == slot:
			return o
		if fallback == null:
			fallback = o
	return fallback


## Tier 2: the cut-off junction assigned to `g` for the pincer on pac `p`,
## or -1 (no pincer: fewer than two hunters, `g` leads, nothing left to
## cover, or `g` is already there; plain tier 1 chase then).
## A pac is faster than a ghost, so chasing from behind never closes the gap:
## only a ghost that gets to a junction first can block it. Candidates are the
## junctions within CUT_RANGE of the pac, away from the lead (cut_junctions).
## Each helper, in ghost id order, takes a distinct one: one it reaches before
## the pac (at their real speeds) if it can, the nearest to the pac among
## those (the tightest trap); otherwise the one it is least late for.
static func pincer_tile(sim: Simulation, g: GhostState, p: PacState) -> int:
	var lvl := sim.level
	var team: Array[GhostState] = []
	for o in sim.state.ghosts:
		if o.mode == GhostState.MODE_ACTIVE and int(sim.state.ghost_target[o.id]) == p.id:
			team.append(o)
	if team.size() < 2 or not team.has(g):
		return -1
	var pt := lvl.idx(p.tx, p.ty)
	var to_pac := DistanceField.from(lvl, pt)
	var lead := team[0]
	for o in team:
		if to_pac[lvl.idx(o.tx, o.ty)] < to_pac[lvl.idx(lead.tx, lead.ty)]:
			lead = o
	if lead == g:
		return -1
	var cands := cut_junctions(lvl, pt, lvl.idx(lead.tx, lead.ty))
	var ps := sim.config.ruleset.pac_speed
	var gs := sim.config.ruleset.ghost_speed
	var taken := PackedInt32Array()
	for o in team:
		if o == lead:
			continue
		var ot := lvl.idx(o.tx, o.ty)
		var best := -1
		var best_first := false
		var best_k := 0
		for e in cands:
			if taken.has(e):
				continue
			var gd := DistanceField.from(lvl, e)[ot]
			if gd >= DistanceField.FAR:
				continue
			# ghost arrives first when gd / gs < pac distance / ps
			var slack := to_pac[e] * gs - gd * ps
			var first := slack > 0
			var k := to_pac[e] if first else -slack
			if best < 0 or (first and not best_first) or (first == best_first and k < best_k):
				best = e
				best_first = first
				best_k = k
		if o == g:
			return best if best >= 0 and DistanceField.from(lvl, best)[ot] > 1 else -1
		if best >= 0:
			taken.append(best)
	return -1


## Junctions within CUT_RANGE path tiles of the pac, except the pac's own tile
## and those on the lead hunter's side (closer to `lead` than the pac is).
static func cut_junctions(lvl: LevelData, pac: int, lead: int) -> PackedInt32Array:
	var jg := JunctionGraph.of(lvl)
	var to_pac := DistanceField.from(lvl, pac)
	var from_lead := DistanceField.from(lvl, lead)
	var out := PackedInt32Array()
	for e in jg.junctions:
		if e != pac and to_pac[e] <= CUT_RANGE and from_lead[e] >= from_lead[pac]:
			out.append(e)
	return out


## The pac's escape junctions: the end of the corridor in each open
## direction from `pac` (the next junction; dead ends are skipped), except
## routes on the lead hunter's side (closer to `lead` than the pac is).
static func escape_junctions(lvl: LevelData, pac: int, lead: int) -> PackedInt32Array:
	var jg := JunctionGraph.of(lvl)
	var from_lead := DistanceField.from(lvl, lead)
	var out := PackedInt32Array()
	for d in Dir.ORDER:
		if lvl.pac_dirs[pac] & (1 << d) == 0:
			continue
		var e := jg.walk(lvl, pac, d)[0]
		if jg.is_junction[e] == 1 and e != pac and from_lead[e] >= from_lead[pac] and not out.has(e):
			out.append(e)
	return out
