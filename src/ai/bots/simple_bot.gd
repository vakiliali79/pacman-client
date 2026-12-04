class_name SimpleBot
extends Controller
## Phase 0 bot: go to the nearest item while avoiding tiles near dangerous
## ghosts. Plans at the next tile centre. Real utility AI arrives in Phase 4.
##
## Skill knobs (offline difficulty). The bot's own RNG never touches the
## simulation's; everything it does goes through the same inputs a player
## sends (no special movement).
##
## `stable_nav` (on for every bot the game and the server create; off only
## for `SimpleBot.new()`, the frozen reference controller of the determinism
## suite, whose recorded hashes depend on its exact Phase 0/1 behaviour):
## * an item on the planning tile counts as reached: the bot keeps going and
##   eats it (before, it planned past it and reversed on the spot, forever);
## * just past a centre (within the late-cornering window) it checks whether
##   the route turns at that centre and takes the turn late; before, after a
##   reversal it re-crossed that centre in the same tick and shuttled across
##   it forever;
## * a bot standing at a centre (stopped at a wall, or arriving) always
##   decides again instead of waiting for a new tile;
## * the fallback move only uses directions a pac may take and prefers the
##   one furthest from the nearest dangerous ghost;
## * stuck detection: no movement for STUCK_STILL ticks, or at most
##   STUCK_TILES distinct tiles in STUCK_WINDOW ticks, switches the bot to
##   recovery: it walks (normally, through the maze) to a random tile at
##   least RECOVER_MIN_DIST away, then resumes. During the detour it keeps
##   only a 1-tile safety margin from ghosts, so a ghost waiting near the
##   only exit of a pocket no longer pins it there. Repeated stuck episodes
##   pick a new detour each time.
##
## Mode 2 (Arena large_timed, Phase 3.3), with `stable_nav` only; modes 0
## and 1 never take these paths, so their behaviour is unchanged:
## * the maze never refills, so once no item is left the bot goes for the
##   bonus fruit while it is up, and otherwise ROAMS: it walks to a random
##   reachable tile at least ROAM_MIN_DIST steps away (the same pick the
##   stuck recovery uses), with its normal ghost avoidance, then picks the
##   next one. A roam target not reached within ROAM_TICKS is replaced, and
##   one cut off by a ghost's danger zone is replaced at once (up to
##   ROAM_RETRIES picks per decision) instead of escaping in place;
## * a hunting bot (Hard) that is powered also chases rivals it can eat
##   (alive, not powered, not shielded), besides frightened ghosts.

const STUCK_STILL := 20           ## ticks without moving while alive
const STUCK_WINDOW := 120         ## 4 s
const STUCK_TILES := 3
const RECOVER_MIN_DIST := 8
const RECOVER_TICKS := 150        ## give up a detour after 5 s
const ROAM_MIN_DIST := 12         ## mode 2, empty maze (design 3.5)
const ROAM_TICKS := 300           ## pick a new roam target after 10 s
const ROAM_RETRIES := 3           ## new roam tiles tried when the current one is cut off

var danger_radius := 2
## Percent chance, per decision, to pick a random open direction instead.
var mistake_pct := 0
## Hunt frightened ghosts / weaker rivals when powered.
var hunts := false
var stable_nav := false

## Diagnostics (read by tests and tools/ai/stuck_scan.gd).
var stuck_detected := 0
var recoveries_done := 0
var roam_targets := 0             ## mode 2: roam targets picked
var roam_reached := 0             ## mode 2: roam targets reached

var _last_decision_tile: int = -1
var _late_tile: int = -1
var _rng := DetRng.new()
# stuck detection
var _last_pos := -1
var _still := 0
var _recent := PackedInt32Array()
var _recover_tile := -1
var _recover_left := 0
# mode 2 roaming
var _roam_tile := -1
var _roam_left := 0


static func with_skill(difficulty: int, seed_value: int) -> SimpleBot:
	var b := navigator(seed_value)
	match difficulty:
		Difficulty.EASY:
			b.danger_radius = 1
			b.mistake_pct = 25
		Difficulty.NORMAL:
			b.danger_radius = 2
			b.mistake_pct = 8
		_:
			b.danger_radius = 3
			b.mistake_pct = 0
			b.hunts = true
	return b


## Default skill with the navigation fixes and stuck recovery (server bots).
static func navigator(seed_value: int = 1) -> SimpleBot:
	var b := SimpleBot.new()
	b._rng.reseed(seed_value)
	b.stable_nav = true
	return b


func is_recovering() -> bool:
	return _recover_tile >= 0


func decide(sim: Simulation, slot: int) -> int:
	var p := sim.state.pacs[slot]
	if not p.alive:
		if stable_nav:
			_reset_tracking()
		return Dir.NONE
	var lvl := sim.level
	# Plan from the next tile centre the pac will reach; the turn is buffered
	# and executes there (same rules as a human swipe).
	var cx := p.tx
	var cy := p.ty
	if p.prog > 0:
		cx += Dir.DX[p.dir]
		cy += Dir.DY[p.dir]
	var start := lvl.idx(cx, cy)
	var in_late_window := p.prog > 0 and p.prog <= sim.config.ruleset.corner_window
	var roaming := false
	if stable_nav:
		_watch_progress(sim, p)
		if sim.config.mode == MatchConfig.MODE_ARENA_TIMED:
			roaming = _update_roam(sim, p)
		if not in_late_window:
			_late_tile = -1   # late turn checked once per pass, not once per tile
	var new_tile := start != _last_decision_tile
	if not new_tile and p.dir != Dir.NONE and not (stable_nav and p.prog == 0):
		return Dir.NONE
	_last_decision_tile = start
	# (stable_nav: roll for a mistake once per tile, not on every re-decision)
	if (new_tile or not stable_nav) and mistake_pct > 0 and _rng.range_n(100) < mistake_pct:
		var opts: Array[int] = []
		for o in Dir.ORDER:
			if o != Dir.opposite(p.dir) and lvl.pac_dirs[start] & (1 << o) != 0:
				opts.append(o)
		if not opts.is_empty():
			return opts[_rng.range_n(opts.size())]
	var blocked := PackedByteArray()
	blocked.resize(lvl.width * lvl.height)
	var goal := sim.state.items
	var hunting := false
	# recovering from a stuck spot (typically a pocket whose exit a ghost is
	# guarding): accept more risk, like a player making a dash for it
	var radius := mini(danger_radius, 1) if stable_nav and is_recovering() else danger_radius
	if p.power_ticks == 0:
		for g in sim.state.ghosts:
			if g.mode != GhostState.MODE_ACTIVE:
				continue
			for dy in range(-radius, radius + 1):
				for dx in range(-radius, radius + 1):
					if absi(dx) + absi(dy) <= radius:
						blocked[lvl.idx(g.tx + dx, g.ty + dy)] = 1
	elif hunts and p.power_ticks > 45:
		var prey := PackedByteArray()
		prey.resize(lvl.width * lvl.height)
		var any := false
		for g in sim.state.ghosts:
			if g.mode == GhostState.MODE_FRIGHTENED:
				prey[lvl.idx(g.tx, g.ty)] = 1
				any = true
		if stable_nav and sim.config.mode == MatchConfig.MODE_ARENA_TIMED:
			for r in sim.state.pacs:
				if r.id != p.id and r.alive and r.power_ticks == 0 and r.shield_ticks == 0:
					prey[lvl.idx(r.tx, r.ty)] = 1
					any = true
		if any:
			goal = prey
			hunting = true
	blocked[start] = 0
	if roaming and not hunting:
		goal = _roam_goal(sim)
	if stable_nav and is_recovering():
		var detour := PackedByteArray()
		detour.resize(lvl.width * lvl.height)
		detour[_recover_tile] = 1
		goal = detour
		hunting = false
	if stable_nav and in_late_window:
		# Just past a centre: a turn there is still possible (late cornering).
		# Needed after a reversal: reversing and re-crossing the centre behind
		# happen in the same tick, so the turn the route needs at that centre
		# could never be asked for in time, and planning from the next tile
		# reversed the pac again (it shuttled across that centre forever).
		var cur := lvl.idx(p.tx, p.ty)
		var key := cur * 8 + p.dir
		if key != _late_tile:
			_late_tile = key
			var was := blocked[cur]
			blocked[cur] = 0
			var late := GridBfs.first_step_to(lvl, cur, goal, blocked)
			blocked[cur] = was
			if late != Dir.NONE and late != p.dir and late != Dir.opposite(p.dir) and lvl.pac_dirs[cur] & (1 << late) != 0:
				return late
	if stable_nav and p.prog > 0 and goal[start] != 0:
		# the tile ahead is the goal: arrive there (and eat) instead of
		# planning past it, which reversed the pac before the pickup point
		_last_decision_tile = -1   # decide again at the centre
		return Dir.NONE
	var d := GridBfs.first_step_to(lvl, start, goal, blocked)
	if d == Dir.NONE and hunting:
		d = GridBfs.first_step_to(lvl, start, sim.state.items, blocked)
	if d == Dir.NONE and roaming and not (stable_nav and is_recovering()):
		# the roam goal (or the fruit) lies in a ghost's danger zone: choose
		# another roam tile instead of the escape direction, which in a
		# corridor alternated between the two tiles ahead and shuttled the
		# pac on one spot until the stuck recovery fired
		for k in ROAM_RETRIES:
			_pick_roam_tile(lvl, lvl.idx(p.tx, p.ty))
			var alt := PackedByteArray()
			alt.resize(lvl.width * lvl.height)
			alt[_roam_tile] = 1
			d = GridBfs.first_step_to(lvl, start, alt, blocked)
			if d != Dir.NONE:
				_last_decision_tile = start
				break
	# (recovering with the detour cut off by a ghost: keep the target and
	# evade below until the way opens, or the detour times out)
	if d == Dir.NONE:
		if stable_nav:
			return _escape_dir(sim, p, start)
		# Nothing safe: any open direction that is not straight into a ghost.
		for o in Dir.ORDER:
			if lvl.is_open(cx + Dir.DX[o], cy + Dir.DY[o]):
				return o
	return d


## Fallback when no safe path exists: a direction a pac may take from
## `start`, preferring no reversal and the largest distance to the nearest
## active ghost.
func _escape_dir(sim: Simulation, p: PacState, start: int) -> int:
	var lvl := sim.level
	var sx := start % lvl.width
	var sy := start / lvl.width
	var best := Dir.NONE
	var best_score := -0x7FFFFFFF
	for o in Dir.ORDER:
		if lvl.pac_dirs[start] & (1 << o) == 0:
			continue
		var nx := sx + Dir.DX[o]
		var ny := sy + Dir.DY[o]
		var near := 1 << 20
		for g in sim.state.ghosts:
			if g.mode == GhostState.MODE_ACTIVE:
				near = mini(near, _wrap_dist(lvl, nx, ny, g.tx, g.ty))
		var score := near * 4 - (2 if o == Dir.opposite(p.dir) else 0)
		if score > best_score:
			best_score = score
			best = o
	return best


static func _wrap_dist(lvl: LevelData, ax: int, ay: int, bx: int, by: int) -> int:
	var dx := absi(ax - bx)
	var dy := absi(ay - by)
	return mini(dx, lvl.width - dx) + mini(dy, lvl.height - dy)


# --- stuck detection and recovery ------------------------------------------------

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
		if lvl.idx(p.tx, p.ty) == _recover_tile and p.prog == 0 or _recover_left <= 0:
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
		_begin_recovery(sim, p)


func _begin_recovery(sim: Simulation, p: PacState) -> void:
	var lvl := sim.level
	var here := lvl.idx(p.tx, p.ty)
	var dist := _distances(lvl, here)
	var far: PackedInt32Array = []
	for t in dist.size():
		if dist[t] >= RECOVER_MIN_DIST:
			far.append(t)
	_recent.resize(0)
	_still = 0
	if far.is_empty():
		return
	_recover_tile = far[_rng.range_n(far.size())]
	_recover_left = RECOVER_TICKS
	_last_decision_tile = -1


# --- mode 2: roaming on an empty maze ------------------------------------------

## Called every tick in mode 2. Returns true while the bot should roam (no
## item left). Keeps the roam target: replaced when reached, after
## ROAM_TICKS, or when items are back (never, in Phase 3).
func _update_roam(sim: Simulation, p: PacState) -> bool:
	if sim.state.items_left > 0:
		_roam_tile = -1
		return false
	var lvl := sim.level
	var here := lvl.idx(p.tx, p.ty)
	if _roam_tile >= 0:
		_roam_left -= 1
		# on the tile counts as reached: a pac passes a centre within a tick,
		# so waiting for prog == 0 made it reverse onto the tile forever
		if here == _roam_tile:
			roam_reached += 1
			_roam_tile = -1
		elif _roam_left <= 0:
			_roam_tile = -1
	if _roam_tile < 0:
		_pick_roam_tile(lvl, here)
	return true


## A random reachable tile at least ROAM_MIN_DIST steps away.
func _pick_roam_tile(lvl: LevelData, here: int) -> void:
	var dist := _distances(lvl, here)
	var far: PackedInt32Array = []
	for t in dist.size():
		if dist[t] >= ROAM_MIN_DIST:
			far.append(t)
	if not far.is_empty():
		_roam_tile = far[_rng.range_n(far.size())]
		_roam_left = ROAM_TICKS
		roam_targets += 1
		_last_decision_tile = -1


## The goal while roaming: the bonus fruit while it is up, else the roam tile.
func _roam_goal(sim: Simulation) -> PackedByteArray:
	var lvl := sim.level
	var g := PackedByteArray()
	g.resize(lvl.width * lvl.height)
	if sim.state.bonus_ticks > 0 and lvl.bonus_tile >= 0:
		g[lvl.bonus_tile] = 1
	elif _roam_tile >= 0:
		g[_roam_tile] = 1
	return g


func _end_recovery() -> void:
	_recover_tile = -1
	_recover_left = 0
	_recent.resize(0)
	_still = 0
	_last_decision_tile = -1


func _reset_tracking() -> void:
	_late_tile = -1
	_last_pos = -1
	_still = 0
	_recent.resize(0)
	_recover_tile = -1
	_recover_left = 0
	_roam_tile = -1
	_roam_left = 0
	_last_decision_tile = -1


## Walking distance (tiles) from `from` to every tile a pac can reach; -1
## for the rest.
static func _distances(lvl: LevelData, from: int) -> PackedInt32Array:
	var n := lvl.width * lvl.height
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(-1)
	var queue := PackedInt32Array([from])
	dist[from] = 0
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var x := cur % lvl.width
		var y := cur / lvl.width
		for d in Dir.ORDER:
			if lvl.pac_dirs[cur] & (1 << d) == 0:
				continue
			var t := lvl.idx(x + Dir.DX[d], y + Dir.DY[d])
			if dist[t] < 0:
				dist[t] = dist[cur] + 1
				queue.append(t)
	return dist
