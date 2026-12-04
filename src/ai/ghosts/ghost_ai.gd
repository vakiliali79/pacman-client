class_name GhostAI
## Version 4 ghost AI for the Arena modes (docs/phase4-plan.md, P1-P3).
## Classic and versions 2/3 never come here (Simulation.ghost_tier < 0 ->
## GhostBrain). Deterministic: only simulation state, the static maze and the
## simulation RNG; decisions at tile centres, ghosts in id order.
##
## Tiers (Ruleset.ghost_tier, by difficulty):
## * 0 Easy: the legacy simple brain (straight-line steering, nearest pac).
## * 1 Normal: shortest-path steering (DistanceField) towards a personality
##   target on the hunted pac.
## * 2 Hard: tier 1 + coordinated pincers (Phase 4.4).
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
const DRIFT_NEAR := 8     ## Drifter: retreats to its corner within this path distance
const FLEE_RADIUS := 8    ## flee Charged pacs within this path distance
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
	if sim.is_scatter():
		goal = scatter_tile(lvl, g)
	else:
		var p := select_target(sim, g, here)
		if p == null:
			return options[sim.state.rng.range_n(options.size())]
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
		var u := -dist + (W_LEADER if p.score == top else 0) - W_SPREAD * hunters(sim, p.id, g.id)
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
			if DistanceField.from(lvl, pt)[here] <= DRIFT_NEAR:
				return scatter_tile(lvl, g)
	return pt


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
