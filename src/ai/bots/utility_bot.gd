class_name UtilityBot
extends Controller
## Phase 4.5 player bot (docs/phase4-plan.md P5): utility planning over the
## tiles it can reach safely, driven by a BotProfile (Easy, Normal, Hard,
## Expert x Balanced, Glutton, Coward, Predator). SimpleBot stays the frozen
## reference bot of the determinism suite and the Phase 3 scans.
##
## Each decision (once per tile, planned from the next tile centre, the way
## a buffered swipe works):
## * danger: path distance from every threat (ghosts that can kill this pac,
##   and with `fears_rivals` Charged rival pacs). Ghosts are threats unless
##   this pac is Charged or shielded (any version: a Charged pac cannot be
##   killed by a ghost), and in versions 2/3 a frightened ghost is a threat
##   only when its fright is about to end;
## * safe region: a BFS from the planning tile over tiles the pac reaches at
##   least `margin` tiles before any threat (arrival-time comparison);
## * goals in that region within `lookahead` tiles, by utility
##   value / (distance + 2): pellets, power orbs (power play: worth more with
##   danger near), the bonus fruit if reachable before it expires, and while
##   Charged prey it can reach before the charge runs out (v4 Arena: any
##   ghost; v2/v3: frightened ghosts; with `hunt_rivals` uncharged rivals);
## * nothing safe: flee to the open neighbour farthest from the threats.
## Navigation safeguards carried over from SimpleBot (stable navigation):
## late cornering just past a centre, arrival on a goal tile, stuck
## detection with a random detour, and mode 2 roaming once the maze is
## empty. The bot only returns directions, like a player's swipe.

enum Mode { FORAGE, POWER, HUNT, BONUS, FLEE, ROAM, RECOVER }
const MODE_NAMES: Array[String] = ["Forage", "Power", "Hunt", "Bonus", "Flee", "Roam", "Recover"]

const STUCK_STILL := 20
const STUCK_WINDOW := 120
const STUCK_TILES := 3
const RECOVER_MIN_DIST := 8
const RECOVER_TICKS := 150
const ROAM_MIN_DIST := 12
const ROAM_TICKS := 300
const SAFE_CHARGE := 20     ## charge ticks still counted as protection
const POWER_NEAR := 8       ## power play: danger within this many tiles
const RACE_LEAD := 3        ## contest: a rival this much closer takes the item
const RIVAL_REACH := 6      ## rivals flee as fast as a pac: hunt only close ones
const RACE_HUNT_RESERVE := 100  ## race_aware hunting reserve in Arena FFA
const SURE_CATCH := 6         ## chains: a ghost this close outranks an orb
const APPROACH_NEAR := 4    ## a ghost this near, approached head-on, needs a real gap

var profile: BotProfile

## Diagnostics (tests, tournament).
var mode := Mode.FORAGE
var mode_ticks := PackedInt32Array()   ## decisions per mode
var stuck_detected := 0
var recoveries_done := 0

var _rng := DetRng.new()
var _last_decision_tile := -1
var _late_key := -1
var _last_pos := -1
var _still := 0
var _recent := PackedInt32Array()
var _recover_tile := -1
var _recover_left := 0
var _roam_tile := -1
var _roam_left := 0

# shared ghost danger field: sim instance id -> [threat tiles, field, level]
static var _ghost_fields := {}


func _init(profile_: BotProfile = null, seed_value: int = 1) -> void:
	profile = profile_ if profile_ != null else BotProfile.make(BotProfile.Skill.NORMAL)
	_rng.reseed(seed_value)
	mode_ticks.resize(Mode.size())


static func with_profile(skill: int, style: int, seed_value: int) -> UtilityBot:
	return UtilityBot.new(BotProfile.make(skill, style), seed_value)


func decide(sim: Simulation, slot: int) -> int:
	var p := sim.state.pacs[slot]
	if not p.alive:
		_reset()
		return Dir.NONE
	var lvl := sim.level
	_watch_progress(sim, p)
	var cx := p.tx + (Dir.DX[p.dir] if p.prog > 0 else 0)
	var cy := p.ty + (Dir.DY[p.dir] if p.prog > 0 else 0)
	var start := lvl.idx(cx, cy)
	var in_late := p.prog > 0 and p.prog <= sim.config.ruleset.corner_window
	var new_tile := start != _last_decision_tile
	if not new_tile and p.dir != Dir.NONE and p.prog != 0 and not in_late:
		return Dir.NONE
	if new_tile and profile.mistake_pct > 0 and _rng.range_n(100) < profile.mistake_pct:
		_last_decision_tile = start
		var opts: Array[int] = []
		for o in Dir.ORDER:
			if o != Dir.opposite(p.dir) and lvl.pac_dirs[start] & (1 << o) != 0:
				opts.append(o)
		if not opts.is_empty():
			return opts[_rng.range_n(opts.size())]
	var threats := _threats(sim, p)
	if in_late:
		# just past a centre: a turn there is still possible (late cornering)
		var cur := lvl.idx(p.tx, p.ty)
		var key := cur * 8 + p.dir
		if key != _late_key:
			_late_key = key
			var late := _plan(sim, p, cur, threats)
			if late[0] != Dir.NONE and late[0] != p.dir and late[0] != Dir.opposite(p.dir) and lvl.pac_dirs[cur] & (1 << late[0]) != 0:
				return late[0]
		if not new_tile:
			return Dir.NONE
	else:
		_late_key = -1
	_last_decision_tile = start
	var plan := _plan(sim, p, start, threats)
	mode = plan[2]
	mode_ticks[mode] += 1
	if p.prog > 0 and plan[1] == start:
		_last_decision_tile = -1   # the goal is the tile ahead: arrive, decide again there
		return Dir.NONE
	return plan[0]


## [first direction, goal tile, mode] from `start`.
func _plan(sim: Simulation, p: PacState, start: int, threats: Array) -> Array:
	var lvl := sim.level
	var st := sim.state
	var n := lvl.width * lvl.height
	var ghost_f: PackedInt32Array = threats[0]
	var rival_fs: Array = threats[1]
	var guarded := _protected(sim, p)
	var charge := p.power_ticks if p.power_ticks > 0 else 0
	var margin := profile.margin
	if is_recovering():
		margin = 0
	# BFS over the safe region; first[t] = first direction from start
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(-1)
	var first := PackedByteArray()
	first.resize(n)
	# routes: pellets collected along the BFS path to each tile
	var gain := PackedInt32Array()
	if profile.routes:
		gain.resize(n)
	var queue := PackedInt32Array()
	queue.resize(n)
	var tail := 1
	queue[0] = start
	dist[start] = 0
	first[start] = Dir.NONE
	var head := 0
	var near_danger := _danger(ghost_f, rival_fs, start, guarded)

	var best_t := -1
	var best_u := 0
	var best_mode := Mode.FORAGE
	var nearest_item := -1
	var timed := sim.config.mode == MatchConfig.MODE_ARENA_TIMED
	var reserve := profile.hunt_reserve
	if profile.race_aware and sim.config.mode == MatchConfig.MODE_ARENA_FFA:
		reserve = maxi(reserve, RACE_HUNT_RESERVE)
	var hunting := charge > reserve + SAFE_CHARGE and profile.hunts
	var roam_goal := _roam_goal(sim, p) if st.items_left == 0 else -1
	var race: Array = _rival_fields(sim, p) if profile.contest and st.items_left > 0 else []
	var nbr := DistanceField.neighbours(lvl)
	var bounded := roam_goal < 0 and _recover_tile < 0
	var items := st.items
	var has_rivals := not rival_fs.is_empty()
	var check_ghosts := not guarded and not ghost_f.is_empty()
	var horizon := profile.danger_horizon
	var exact := profile.exact_timing
	var approach_gap := maxi(margin, 1)
	var ps := sim.config.ruleset.pac_speed
	var gs := sim.config.ruleset.ghost_speed
	while head < tail:
		var c := queue[head]
		head += 1
		var d := dist[c]
		# goal value of c
		if c != start or p.prog > 0:
			var v := 0
			var m := Mode.FORAGE
			var item := items[c]
			if item == LevelData.ITEM_PELLET:
				v = profile.w_pellet
				if profile.routes:
					v = profile.w_pellet * gain[c]
			elif item == LevelData.ITEM_POWER:
				v = profile.w_power if charge == 0 else profile.w_power / 3
				if timed:
					v += profile.orb_control
				m = Mode.POWER
				if profile.power_play and charge == 0 and near_danger <= POWER_NEAR:
					v += 4 * profile.w_power
			if item != LevelData.ITEM_NONE and nearest_item < 0:
				nearest_item = c
			var extra := 0
			if st.bonus_ticks > 0 and c == lvl.bonus_tile and d * 1024 / ps < st.bonus_ticks:
				extra += profile.w_bonus
				m = Mode.BONUS
			if hunting and d * 1024 / ps < charge - reserve:
				var prey := _prey_at(sim, p, c, d)
				if prey > 0:
					extra += profile.w_hunt * prey
					if profile.chains and timed and d <= SURE_CATCH:
						extra += profile.orb_control   # a ghost this close first, then the orbs
					m = Mode.HUNT
			# routes: any goal also earns the pellets on the way to it
			if profile.routes and item != LevelData.ITEM_PELLET and v + extra > 0:
				extra += profile.w_pellet * gain[c]
			var total := v + extra
			if c == roam_goal and total == 0:
				total = 1
				m = Mode.ROAM
			if c == _recover_tile:
				total = 1000
				m = Mode.RECOVER
			if total > 0 and (d <= profile.lookahead or m == Mode.ROAM or m == Mode.RECOVER):
				var u := total * 1000 / (d + 2)
				# race awareness halves the item's value when a rival clearly
				# gets there first; checked only when the tile could win (the
				# discount never raises a value)
				if (best_t < 0 or u > best_u) and v > 0 and m != Mode.RECOVER and d <= profile.lookahead:
					for rf: PackedInt32Array in race:
						if rf[c] + RACE_LEAD <= d:
							u = (maxi(1, v / 2) + extra) * 1000 / (d + 2)
							break
				if best_t < 0 or u > best_u:
					best_u = u
					best_t = c
					best_mode = m
		# past the lookahead only roam and recovery goals count: once a goal
		# is found, farther tiles cannot change the choice
		if bounded and best_t >= 0 and d >= profile.lookahead:
			continue
		for e in 4:
			var j := nbr[c * 4 + e]
			if j < 0 or dist[j] >= 0:
				continue
			var o: int = Dir.ORDER[e]
			var nd := d + 1
			# safety, inlined from _safe() (the hot loop)
			if has_rivals:
				var caught := false
				for f: PackedInt32Array in rival_fs:
					if f[j] - nd <= margin:
						caught = true
						break
				if caught:
					continue
			if check_ghosts:
				var gj := ghost_f[j]
				if gj <= horizon:
					if exact:
						if gj * ps <= (nd + margin) * gs:
							continue
					elif gj - nd <= margin:
						continue
					# a step toward a near ghost closes the gap from both sides:
					# arriving first is not enough (the corridor becomes a trap)
					if gj < ghost_f[c] and gj <= APPROACH_NEAR and gj - nd <= approach_gap:
						continue
			dist[j] = nd
			first[j] = o if c == start else first[c]
			if profile.routes:
				gain[j] = gain[c] + (1 if items[j] == LevelData.ITEM_PELLET else 0)
			queue[tail] = j
			tail += 1
	if best_t < 0 and nearest_item >= 0 and profile.sees_far:
		best_t = nearest_item
	if best_t < 0 and tail > 1:
		# nothing to collect in reach: roam to a far tile of the safe region
		best_t = _pick_in(queue, tail, dist)
		best_mode = Mode.ROAM
		if st.items_left == 0:
			_roam_tile = best_t
			_roam_left = ROAM_TICKS
	if best_t >= 0 and (best_t != start or p.prog > 0):
		return [int(first[best_t]) if best_t != start else Dir.NONE, best_t, best_mode]
	return [_escape(sim, start, ghost_f, rival_fs, guarded), -1, Mode.FLEE]


## A random tile of the BFS order at least ROAM_MIN_DIST away (else the
## farthest).
func _pick_in(queue: PackedInt32Array, tail: int, dist: PackedInt32Array) -> int:
	var far := PackedInt32Array()
	for i in tail:
		if dist[queue[i]] >= ROAM_MIN_DIST:
			far.append(queue[i])
	return far[_rng.range_n(far.size())] if not far.is_empty() else queue[tail - 1]


## True while ghosts cannot kill this pac (Charged or shielded, with time left).
static func _protected(_sim: Simulation, p: PacState) -> bool:
	return p.power_ticks > SAFE_CHARGE or p.shield_ticks > SAFE_CHARGE


## [ghost field (shared per tick), [rival fields]] for this pac.
func _threats(sim: Simulation, p: PacState) -> Array:
	var rivals: Array = []
	if profile.fears_rivals and p.power_ticks == 0 and p.shield_ticks <= SAFE_CHARGE:
		for r in sim.state.pacs:
			if r.id != p.id and r.alive and r.power_ticks > SAFE_CHARGE:
				rivals.append(DistanceField.from(sim.level, sim.level.idx(r.tx, r.ty)))
	return [ghost_field(sim), rivals]


## Path distance to the nearest ghost that can kill an unprotected pac.
## Shared by the bots of a simulation: recomputed only when the threat
## tiles change (the cache is keyed by them, so it can never be stale).
static func ghost_field(sim: Simulation) -> PackedInt32Array:
	var lvl := sim.level
	var sources := PackedInt32Array()
	for g in sim.state.ghosts:
		var killer := g.mode == GhostState.MODE_ACTIVE or (g.mode == GhostState.MODE_FRIGHTENED and g.mode_ticks < 30)
		if not killer:
			continue
		sources.append(lvl.idx(g.tx, g.ty))
		if g.prog > 0 and g.dir != Dir.NONE:
			sources.append(lvl.idx(g.tx + Dir.DX[g.dir], g.ty + Dir.DY[g.dir]))
	if sources.is_empty():
		return PackedInt32Array()
	var key := sim.get_instance_id()
	var hit: Array = _ghost_fields.get(key, [])
	if not hit.is_empty() and hit[0] == sources and hit[2] == lvl:
		return hit[1]
	if _ghost_fields.size() > 64:
		_ghost_fields.clear()
	var f := DistanceField.multi(lvl, sources)
	_ghost_fields[key] = [sources, f, lvl]
	return f


## True when the pac, `dist` tiles from tile `t`, gets there with room to
## spare: `margin` tiles before any threat (exact_timing: ghosts compared by
## arrival time at their real speed).
func _safe(ghost_f: PackedInt32Array, rival_fs: Array, t: int, dist: int, guarded: bool, margin: int, ps: int, gs: int) -> bool:
	for f: PackedInt32Array in rival_fs:
		if f[t] - dist <= margin:
			return false
	if guarded or ghost_f.is_empty():
		return true
	var g := ghost_f[t]
	if g > profile.danger_horizon:
		return true
	if profile.exact_timing:
		return g * ps > (dist + margin) * gs
	return g - dist > margin


## Path-distance fields of the other alive pacs (race awareness); fields
## from a tile are cached on the level, so this costs no search.
static func _rival_fields(sim: Simulation, p: PacState) -> Array:
	var out: Array = []
	for r in sim.state.pacs:
		if r.id != p.id and r.alive:
			out.append(DistanceField.from(sim.level, sim.level.idx(r.tx, r.ty)))
	return out


func _danger(ghost_f: PackedInt32Array, rival_fs: Array, t: int, guarded: bool) -> int:
	var d := DistanceField.FAR
	if not guarded and not ghost_f.is_empty() and ghost_f[t] <= profile.danger_horizon:
		d = ghost_f[t]
	for f: PackedInt32Array in rival_fs:
		d = mini(d, f[t])
	return d


## Prey value on tile `t` for a Charged pac, in units of w_hunt and by
## points: a ghost 2 (200+ points), an uncharged, unshielded rival 5 (500+
## points; with hunt_rivals).
func _prey_at(sim: Simulation, p: PacState, t: int, dist: int) -> int:
	var lvl := sim.level
	var n := 0
	for g in sim.state.ghosts:
		var edible := g.mode == GhostState.MODE_FRIGHTENED or (sim.ghost_tier >= 0 and g.mode == GhostState.MODE_ACTIVE)
		if edible and lvl.idx(g.tx, g.ty) == t and _catchable(sim, p, dist):
			# chain-aware: the next ghost of a chain is worth 200 << chain
			n += (2 << mini(p.ghost_chain, 3)) if profile.chains else 2
	if profile.hunt_rivals and sim.config.mode != MatchConfig.MODE_CLASSIC and dist <= RIVAL_REACH:
		for r in sim.state.pacs:
			if r.id != p.id and r.alive and r.power_ticks == 0 and r.shield_ticks == 0 and lvl.idx(r.tx, r.ty) == t:
				n += 5
	return n


## exact_timing: a ghost within the flee radius runs from this pac at
## fright speed, so the pac only closes the gap at the speed difference;
## chase it only if that closes `dist` tiles before the charge runs out.
func _catchable(sim: Simulation, p: PacState, dist: int) -> bool:
	if not profile.exact_timing or dist > GhostAI.FLEE_RADIUS:
		return true
	var r := sim.config.ruleset
	var closing := r.pac_speed - r.ghost_fright_speed
	return closing > 0 and dist * 1024 / closing < p.power_ticks - profile.hunt_reserve


## Boxed in (no safe tile beyond the planning tile): the first step of the
## route to the tile with the most slack (threat distance minus own
## distance) anywhere in the maze; ties keep BFS order.
func _escape(sim: Simulation, start: int, ghost_f: PackedInt32Array, rival_fs: Array, guarded: bool) -> int:
	var lvl := sim.level
	var n := lvl.width * lvl.height
	var nbr := DistanceField.neighbours(lvl)
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(-1)
	var first := PackedByteArray()
	first.resize(n)
	var queue := PackedInt32Array()
	queue.resize(n)
	queue[0] = start
	dist[start] = 0
	var tail := 1
	var head := 0
	var best := Dir.NONE
	var best_v := -0x7FFFFFFF
	while head < tail:
		var c := queue[head]
		head += 1
		if c != start:
			var v := _danger(ghost_f, rival_fs, c, guarded) - dist[c]
			if v > best_v:
				best_v = v
				best = first[c]
		for e in 4:
			var j := nbr[c * 4 + e]
			if j < 0 or dist[j] >= 0:
				continue
			var o: int = Dir.ORDER[e]
			dist[j] = dist[c] + 1
			first[j] = o if c == start else first[c]
			queue[tail] = j
			tail += 1
	return best


# --- stuck detection, recovery and roaming (as SimpleBot's stable navigation)

func is_recovering() -> bool:
	return _recover_tile >= 0


func _watch_progress(sim: Simulation, p: PacState) -> void:
	var lvl := sim.level
	var pos := Movement.world_x(p) * 65536 + Movement.world_y(p)
	_still = _still + 1 if pos == _last_pos else 0
	_last_pos = pos
	_recent.append(lvl.idx(p.tx, p.ty))
	if _recent.size() > STUCK_WINDOW:
		_recent = _recent.slice(_recent.size() - STUCK_WINDOW)
	if is_recovering():
		_recover_left -= 1
		if lvl.idx(p.tx, p.ty) == _recover_tile or _recover_left <= 0:
			if lvl.idx(p.tx, p.ty) == _recover_tile:
				recoveries_done += 1
			_end_recovery()
		return
	var stuck := _still >= STUCK_STILL
	if not stuck and _recent.size() >= STUCK_WINDOW:
		var seen := {}
		for t in _recent:
			seen[t] = true
			if seen.size() > STUCK_TILES:
				break
		stuck = seen.size() <= STUCK_TILES
	if stuck:
		stuck_detected += 1
		var t := _far_tile(lvl, lvl.idx(p.tx, p.ty), RECOVER_MIN_DIST)
		_recent.resize(0)
		_still = 0
		if t >= 0:
			_recover_tile = t
			_recover_left = RECOVER_TICKS
			_last_decision_tile = -1


func _end_recovery() -> void:
	_recover_tile = -1
	_recover_left = 0
	_recent.resize(0)
	_still = 0
	_last_decision_tile = -1


## Mode 2, empty maze: a random far tile, replaced when reached or after
## ROAM_TICKS.
func _roam_goal(sim: Simulation, p: PacState) -> int:
	var lvl := sim.level
	var here := lvl.idx(p.tx, p.ty)
	_roam_left -= 1
	if _roam_tile < 0 or here == _roam_tile or _roam_left <= 0:
		_roam_tile = _far_tile(lvl, here, ROAM_MIN_DIST)
		_roam_left = ROAM_TICKS
	return _roam_tile


## A random walkable tile at least `min_d` path tiles from `here`.
func _far_tile(lvl: LevelData, here: int, min_d: int) -> int:
	var f := DistanceField.from(lvl, here)
	var far := PackedInt32Array()
	for t in f.size():
		if f[t] >= min_d and f[t] < DistanceField.FAR:
			far.append(t)
	return far[_rng.range_n(far.size())] if not far.is_empty() else -1


func _reset() -> void:
	_last_decision_tile = -1
	_late_key = -1
	_last_pos = -1
	_still = 0
	_recent.resize(0)
	_recover_tile = -1
	_recover_left = 0
	_roam_tile = -1
	_roam_left = 0
