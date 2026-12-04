class_name Simulation
extends RefCounted
## Deterministic, headless game simulation. Used unchanged by the offline
## client, the authoritative Arena Server and the replay verifier.
##
## Determinism rules: integers only, DetRng only, fixed iteration order,
## no engine time / OS / Node access.
##
## Tick order (part of the rules; docs/01 §4.2):
##   1. inputs -> buffered intents
##   2. timers: power, shield, respawns, ghost modes, scatter/chase phase, bonus
##   3. pac movement (slot order): reversal, late cornering, advance
##   4. ghost movement (id order): decisions at tile centres
##   5. pickups (contested: nearest to the tile centre, tie -> sim RNG)
##   6. collisions pac<->ghost, then pac<->pac, sampled along this tick's paths
##   7. level clear (Classic: next level) / bonus spawn
##   8. end check, tick++

const HZ := 30
const SAMPLES := 8   ## collision samples per tick along each actor's path

var config: MatchConfig
var level: LevelData
var state: SimState
var mode: GameMode
## "" when the config is valid, else a SimVersion.ERR_* code. An invalid
## config (unsupported version, unknown mode, or a mode that does not exist
## in its version) gives an inert simulation: it is created ended and never
## steps. Callers that read external data check SimVersion.check() first.
var config_error: String = ""
## Ghost AI tier: -1 = the legacy brain (versions 2/3, and Classic in every
## version); 0..2 in version 4+ Arena modes (GhostAI), from the ruleset
## (a format 1 ruleset there plays tier 1, the Normal preset).
var ghost_tier: int = -1
## AI profiling (off by default; not part of the state): microseconds spent
## in ghost decisions since creation, and the number of decisions.
var profile := false
var ai_usec := 0
var ai_calls := 0
## Callable(level_index: int) -> LevelData. Default: the first level forever.
var level_source: Callable
var _events: Array[SimEvent] = []

# Per-tick path record for collision sampling (transient, not state).
var _seg := PackedInt32Array()        ## flat (dir, length) pairs
var _seg_from := PackedInt32Array()   ## per actor: first pair index
var _seg_to := PackedInt32Array()
var _sx := PackedInt32Array()         ## per actor: start world position
var _sy := PackedInt32Array()
var _px := PackedInt32Array()         ## per actor: SAMPLES+1 sampled positions
var _py := PackedInt32Array()
var _sampled := PackedByteArray()     ## per actor: samples computed this tick (lazy)


func _init(cfg: MatchConfig, lvl: LevelData, source: Callable = Callable()) -> void:
	config = cfg
	level = lvl
	level_source = source if source.is_valid() else func(_i: int) -> LevelData: return lvl
	state = SimState.new()
	config_error = SimVersion.check(cfg.sim_version, cfg.mode)
	if config_error != "":
		push_warning("Simulation: invalid config (%s): sim_version %d, mode %d" % [config_error, cfg.sim_version, cfg.mode])
		state.ended = true
		return
	mode = Modes.create(cfg.mode)
	if Difficulty.tiered(cfg.mode, cfg.sim_version):
		ghost_tier = cfg.ruleset.ghost_tier if cfg.ruleset.ghost_tier >= 0 else 1
	state.rng.reseed(cfg.seed)
	assert(cfg.player_count <= lvl.pac_spawns.size(), "not enough spawns")
	for i in cfg.player_count:
		var p := PacState.new()
		p.id = i
		state.pacs.append(p)
	for i in cfg.ghost_count:
		var g := GhostState.new()
		g.id = i
		state.ghosts.append(g)
	if ghost_tier >= 1:
		state.ghost_target.resize(cfg.ghost_count)
		state.ghost_target.fill(GhostAI.NO_TARGET)
		state.ghost_lock_until.resize(cfg.ghost_count)
	_load_level(0)
	for p in state.pacs:
		Movement.place_at(p, level, p.spawn_tile)
	mode.on_setup(self)


func restore(bytes: PackedByteArray) -> void:
	var s := SimState.deserialize(bytes)
	if s.level_index != state.level_index:
		level = level_source.call(s.level_index)
	state = s


func is_scatter() -> bool:
	var n := config.ruleset.phase_schedule.size()
	return state.phase_index < n and state.phase_index % 2 == 0


func award(p: PacState, points: int) -> void:
	p.score += points
	p.streak += points
	if p.next_life_at > 0 and p.score >= p.next_life_at:
		p.lives += 1
		p.next_life_at += config.ruleset.extra_life_every
		_events.append(SimEvent.new(SimEvent.Type.EXTRA_LIFE, p.id, p.lives))


## Advances one tick.
func step(frame: InputFrame) -> Array[SimEvent]:
	_events = []
	if state.ended:
		return _events
	var r := config.ruleset
	# 1. inputs -> buffered intents
	for p in state.pacs:
		var d := frame.dirs[p.id] if p.id < frame.dirs.size() else Dir.NONE
		if d != Dir.NONE:
			p.want = d
			p.want_ttl = r.turn_buffer_ticks
		elif p.want_ttl > 0:
			p.want_ttl -= 1
			if p.want_ttl == 0:
				p.want = Dir.NONE
	# 2. timers
	_tick_timers()
	# 3. pacs
	_seg.resize(0)
	var n_p := state.pacs.size()
	var n_a := n_p + state.ghosts.size()
	_seg_from.resize(n_a); _seg_to.resize(n_a); _sx.resize(n_a); _sy.resize(n_a)
	for p in state.pacs:
		_begin_path(p.id, p)
		p.prev_tile = Movement.nearest_tile(p, level)
		if p.alive:
			_move_pac(p)
		_seg_to[p.id] = _seg.size()
	# 4. ghosts
	for g in state.ghosts:
		var k := n_p + g.id
		_begin_path(k, g)
		g.prev_tile = Movement.nearest_tile(g, level)
		_move_ghost(g, k)
		_seg_to[k] = _seg.size()
	_sampled.resize(n_a)
	_sampled.fill(0)
	_px.resize(n_a * (SAMPLES + 1))
	_py.resize(n_a * (SAMPLES + 1))
	# 5. pickups
	_pickups()
	# 6. collisions
	_collide_ghosts()
	_collide_pacs()
	# 7. level progress
	if state.items_left == 0 and mode.on_level_cleared(self):
		_clear_level()
	else:
		_maybe_spawn_bonus()
	# 8. end check
	var reason := mode.check_end(self)
	if reason != GameMode.END_NONE:
		state.ended = true
		state.end_reason = reason
		_events.append(SimEvent.new(SimEvent.Type.MATCH_ENDED, reason))
	state.tick += 1
	return _events


# --- level / reset ---------------------------------------------------------

func _load_level(index: int) -> void:
	state.level_index = index
	if index > 0:
		level = level_source.call(index)
	state.items = level.items.duplicate()
	state.items_left = 0
	for v in state.items:
		if v != LevelData.ITEM_NONE:
			state.items_left += 1
	state.items_initial = state.items_left
	state.bonus_ticks = 0
	state.bonus_spawned = 0
	for p in state.pacs:
		p.spawn_tile = level.pac_spawns[p.id]
	for g in state.ghosts:
		g.spawn_tile = level.ghost_spawns[g.id % level.ghost_spawns.size()]
	reset_phase()
	reset_ghosts()


func reset_phase() -> void:
	state.phase_index = 0
	var sched := config.ruleset.phase_schedule
	state.phase_ticks = sched[0] if sched.size() > 0 else 0


## Puts every ghost back at its spawn (in the house, with staggered release).
func reset_ghosts() -> void:
	var r := config.ruleset
	for g in state.ghosts:
		Movement.place_at(g, level, g.spawn_tile)
		g.force_reverse = false
		if level.has_house():
			g.mode = GhostState.MODE_HOUSE
			g.mode_ticks = r.ghost_release_first + g.id * r.ghost_release_step
			if g.mode_ticks == 0:
				g.mode = GhostState.MODE_LEAVING
		else:
			g.mode = GhostState.MODE_ACTIVE
			g.mode_ticks = 0


func _clear_level() -> void:
	var r := config.ruleset
	var cleared := state.level_index
	_events.append(SimEvent.new(SimEvent.Type.LEVEL_CLEARED, cleared))
	var pts := r.score_level_clear * mini(cleared + 1, r.level_mult_max)
	for p in state.pacs:
		if p.alive or mode.can_respawn(self, p):
			award(p, pts)
			_events.append(SimEvent.new(SimEvent.Type.LEVEL_BONUS, p.id, cleared, pts))
	_load_level(cleared + 1)
	for p in state.pacs:
		p.power_ticks = 0
		p.ghost_chain = 0
		if p.alive or mode.can_respawn(self, p):
			p.alive = true
			p.respawn_ticks = 0
			p.shield_ticks = r.spawn_shield_ticks
			Movement.place_at(p, level, p.spawn_tile)


# --- timers ------------------------------------------------------------------

func _tick_timers() -> void:
	var r := config.ruleset
	var any_power := false
	for p in state.pacs:
		if p.power_ticks > 0:
			p.power_ticks -= 1
			if p.power_ticks == 0:
				p.ghost_chain = 0
		any_power = any_power or p.power_ticks > 0
		if p.shield_ticks > 0:
			p.shield_ticks -= 1
		if not p.alive and p.respawn_ticks > 0:
			p.respawn_ticks -= 1
			if p.respawn_ticks == 0 and mode.can_respawn(self, p):
				p.alive = true
				p.shield_ticks = r.spawn_shield_ticks
				Movement.place_at(p, level, p.spawn_tile)
				_events.append(SimEvent.new(SimEvent.Type.PAC_RESPAWNED, p.id))
				mode.on_pac_respawned(self, p)
	for g in state.ghosts:
		if g.mode_ticks > 0:
			g.mode_ticks -= 1
			if g.mode_ticks == 0:
				match g.mode:
					GhostState.MODE_FRIGHTENED:
						g.mode = GhostState.MODE_ACTIVE
					GhostState.MODE_HOUSE:
						g.mode = GhostState.MODE_LEAVING
					GhostState.MODE_EATEN:   # open level: respawn by timer
						Movement.place_at(g, level, g.spawn_tile)
						g.mode = GhostState.MODE_ACTIVE
						_events.append(SimEvent.new(SimEvent.Type.GHOST_RESPAWNED, g.id))
	# scatter / chase schedule (paused while anyone is powered)
	var sched := r.phase_schedule
	if not any_power and state.phase_index < sched.size():
		state.phase_ticks -= 1
		if state.phase_ticks <= 0:
			state.phase_index += 1
			state.phase_ticks = sched[state.phase_index] if state.phase_index < sched.size() else 0
			for g in state.ghosts:
				if g.mode == GhostState.MODE_ACTIVE:
					g.force_reverse = true
			_events.append(SimEvent.new(SimEvent.Type.PHASE_CHANGED, state.phase_index, 1 if is_scatter() else 0))
	if state.bonus_ticks > 0:
		state.bonus_ticks -= 1
		if state.bonus_ticks == 0:
			_events.append(SimEvent.new(SimEvent.Type.BONUS_EXPIRED, level.bonus_tile))


# --- movement ----------------------------------------------------------------

func _begin_path(k: int, a: ActorState) -> void:
	_seg_from[k] = _seg.size()
	_sx[k] = Movement.world_x(a)
	_sy[k] = Movement.world_y(a)


func _seg_add(dir: int, length: int) -> void:
	if length > 0:
		_seg.append(dir)
		_seg.append(length)


func _move_pac(p: PacState) -> void:
	var r := config.ruleset
	Movement.apply_reversal(p, level)
	var old := Movement.try_late_turn(p, level, r.corner_window)
	if old != Dir.NONE:
		_seg_add(Dir.opposite(old), p.prog)
		_seg_add(p.dir, p.prog)
	var left := r.pac_speed
	if p.slow > 0:
		left = maxi(0, left - r.pellet_slow)
		p.slow = 0
	while left > 0:
		var before := left
		left = Movement.advance(p, level, left)
		if left == before:
			break
		_seg_add(p.dir, before - left)


func _ghost_speed(g: GhostState) -> int:
	var r := config.ruleset
	match g.mode:
		GhostState.MODE_ACTIVE:
			if ghost_tier >= 0 and GhostAI.charged_threat(self, level.idx(g.tx, g.ty)) != null:   # relative fright
				return mini(r.ghost_fright_speed, r.ghost_tunnel_speed) if level.tunnel[Movement.nearest_tile(g, level)] == 1 else r.ghost_fright_speed
			return r.ghost_tunnel_speed if level.tunnel[Movement.nearest_tile(g, level)] == 1 else r.ghost_speed
		GhostState.MODE_FRIGHTENED:
			return mini(r.ghost_fright_speed, r.ghost_tunnel_speed) if level.tunnel[Movement.nearest_tile(g, level)] == 1 else r.ghost_fright_speed
		GhostState.MODE_EATEN:
			return r.ghost_eaten_speed if level.has_house() else 0
		GhostState.MODE_LEAVING:
			return r.ghost_house_speed
	return 0


func _move_ghost(g: GhostState, _k: int) -> void:
	if g.force_reverse and g.is_hunting_ground():
		if g.prog > 0 and g.dir != Dir.NONE:
			g.want = Dir.opposite(g.dir)
			Movement.apply_reversal(g, level)
		elif g.dir != Dir.NONE:
			g.dir = Dir.opposite(g.dir)   # at a centre: the brain may not reverse, so do it here
	g.force_reverse = false
	var left := _ghost_speed(g)
	var homing := g.mode == GhostState.MODE_EATEN or g.mode == GhostState.MODE_LEAVING
	while left > 0:
		if g.prog == 0:
			if g.mode == GhostState.MODE_LEAVING and level.idx(g.tx, g.ty) == level.house_exit:
				g.mode = GhostState.MODE_ACTIVE
				homing = false
				_events.append(SimEvent.new(SimEvent.Type.GHOST_LEFT_HOUSE, g.id))
			elif g.mode == GhostState.MODE_LEAVING and not level.has_house():
				g.mode = GhostState.MODE_ACTIVE
				homing = false
			elif g.mode == GhostState.MODE_EATEN and level.idx(g.tx, g.ty) == level.house_target:
				g.mode = GhostState.MODE_HOUSE
				g.mode_ticks = config.ruleset.ghost_house_return_ticks
				g.dir = Dir.NONE
				_events.append(SimEvent.new(SimEvent.Type.GHOST_RESPAWNED, g.id))
				return
			if homing:
				g.dir = GhostBrain.home_dir(level, g, level.dist_to_house if g.mode == GhostState.MODE_EATEN else level.dist_to_exit)
			elif ghost_tier < 0:
				g.dir = GhostBrain.choose_dir(self, g)
			elif profile:
				var t0 := Time.get_ticks_usec()
				g.dir = GhostAI.choose_dir(self, g)
				ai_usec += Time.get_ticks_usec() - t0
				ai_calls += 1
			else:
				g.dir = GhostAI.choose_dir(self, g)
		var before := left
		left = Movement.advance(g, level, left, homing)
		if left == before:
			break
		_seg_add(g.dir, before - left)


# --- pickups -----------------------------------------------------------------

func _pickups() -> void:
	# claims: tile -> [best distance, slots at that distance...]
	var claims := {}
	for p in state.pacs:
		if not p.alive:
			continue
		var t := Movement.nearest_tile(p, level)
		if state.items[t] == LevelData.ITEM_NONE and not (state.bonus_ticks > 0 and t == level.bonus_tile):
			continue
		var d := Movement.dist_to_centre(p)
		if not claims.has(t) or d < claims[t][0]:
			claims[t] = [d, p.id]
		elif d == claims[t][0]:
			claims[t].append(p.id)
	for t in claims:
		var c: Array = claims[t]
		var winner: int = c[1] if c.size() == 2 else c[1 + state.rng.range_n(c.size() - 1)]
		_pickup(state.pacs[winner], t)


func _pickup(p: PacState, t: int) -> void:
	var r := config.ruleset
	var item := state.items[t]
	if item != LevelData.ITEM_NONE:
		state.items[t] = LevelData.ITEM_NONE
		state.items_left -= 1
		if item == LevelData.ITEM_PELLET:
			award(p, r.score_pellet)
			p.pellets_eaten += 1
			if r.pellet_slow > 0:
				p.slow = 1
			_events.append(SimEvent.new(SimEvent.Type.PELLET_EATEN, p.id, t, r.score_pellet))
		else:
			award(p, r.score_power)
			p.power_ticks = r.fright_ticks
			p.ghost_chain = 0
			if ghost_tier >= 0:
				# relative fright (v4 Arena): no global FRIGHTENED mode; ghosts
				# near the eater turn round, the AI makes them flee it
				var field := DistanceField.from(level, t)
				for g in state.ghosts:
					if g.mode == GhostState.MODE_ACTIVE and field[level.idx(g.tx, g.ty)] <= GhostAI.FLEE_RADIUS:
						g.force_reverse = true
			else:
				for g in state.ghosts:
					if g.is_hunting_ground():
						g.mode = GhostState.MODE_FRIGHTENED
						g.mode_ticks = r.fright_ticks
						g.force_reverse = true
			_events.append(SimEvent.new(SimEvent.Type.POWER_EATEN, p.id, t, r.score_power))
		mode.on_item_collected(self, p, item)
	if state.bonus_ticks > 0 and t == level.bonus_tile:
		var pts := r.score_bonus_per_tier * _bonus_tier()
		state.bonus_ticks = 0
		award(p, pts)
		p.bonuses_eaten += 1
		_events.append(SimEvent.new(SimEvent.Type.BONUS_EATEN, p.id, t, pts))


func _bonus_tier() -> int:
	return mini(state.level_index + 1, config.ruleset.bonus_tier_max)


func _maybe_spawn_bonus() -> void:
	var at := config.ruleset.bonus_at_percent
	if state.bonus_spawned >= at.size() or level.bonus_tile < 0 or state.items_initial == 0:
		return
	var eaten := state.items_initial - state.items_left
	if eaten * 100 >= at[state.bonus_spawned] * state.items_initial:
		state.bonus_spawned += 1
		state.bonus_ticks = config.ruleset.bonus_ticks
		_events.append(SimEvent.new(SimEvent.Type.BONUS_SPAWNED, level.bonus_tile, _bonus_tier()))


# --- collisions --------------------------------------------------------------

## Samples an actor's path at SAMPLES+1 evenly spaced points in time
## (constant speed within a tick); computed only for actors that are near
## another one. Each sub-step moves at most (max speed / SAMPLES) units, far
## below the collision radius, so two actors can never pass through each other
## between samples.
func _sample(k: int) -> void:
	_sampled[k] = 1
	var total := 0
	var i := _seg_from[k]
	while i < _seg_to[k]:
		total += _seg[i + 1]
		i += 2
	var x := _sx[k]
	var y := _sy[k]
	var base := k * (SAMPLES + 1)
	_px[base] = x
	_py[base] = y
	var seg := _seg_from[k]
	var used := 0      # distance consumed in the current segment
	var walked := 0
	for s in range(1, SAMPLES + 1):
		var target := total * s / SAMPLES
		while walked < target:
			var d := _seg[seg]
			var stepn := mini(_seg[seg + 1] - used, target - walked)
			x += Dir.DX[d] * stepn
			y += Dir.DY[d] * stepn
			walked += stepn
			used += stepn
			if used == _seg[seg + 1]:
				seg += 2
				used = 0
		_px[base + s] = x
		_py[base + s] = y


## Cheap reject before the exact test: actors whose last tile centres are more
## than 6 tiles apart (wrap-aware) cannot have come within the radius this
## tick (each path is < 1.3 tiles even with late cornering, and each actor
## is < 1 tile from its centre: worst case < 5 tiles).
func _near(a: ActorState, b: ActorState) -> bool:
	var dx := absi(a.tx - b.tx)
	if dx * 2 > level.width:
		dx = level.width - dx
	var dy := absi(a.ty - b.ty)
	if dy * 2 > level.height:
		dy = level.height - dy
	return dx + dy <= 6


func _wrap_dist(ax: int, ay: int, bx: int, by: int) -> int:
	var w := level.width * Movement.TILE
	var h := level.height * Movement.TILE
	var dx := IntMath.pmod(ax - bx, w)
	var dy := IntMath.pmod(ay - by, h)
	return mini(dx, w - dx) + mini(dy, h - dy)


## True if actors k1 and k2 came within the collision radius during this tick.
func touched(k1: int, k2: int) -> bool:
	if _sampled[k1] == 0:
		_sample(k1)
	if _sampled[k2] == 0:
		_sample(k2)
	var b1 := k1 * (SAMPLES + 1)
	var b2 := k2 * (SAMPLES + 1)
	var radius := config.ruleset.collide_radius
	# cheap reject: end positions far apart (each moves < 1 tile per tick)
	if _wrap_dist(_px[b1 + SAMPLES], _py[b1 + SAMPLES], _px[b2 + SAMPLES], _py[b2 + SAMPLES]) > radius + 2 * Movement.TILE:
		return false
	for s in range(1, SAMPLES + 1):
		if _wrap_dist(_px[b1 + s], _py[b1 + s], _px[b2 + s], _py[b2 + s]) < radius:
			return true
	return false


func _collide_ghosts() -> void:
	var r := config.ruleset
	var n_p := state.pacs.size()
	for p in state.pacs:
		if not p.alive:
			continue
		for g in state.ghosts:
			if (g.mode != GhostState.MODE_ACTIVE and g.mode != GhostState.MODE_FRIGHTENED) or not _near(p, g) or not touched(p.id, n_p + g.id):
				continue
			# v4 Arena (relative fright): any Charged pac eats the ACTIVE ghost it touches
			if g.mode == GhostState.MODE_FRIGHTENED or (ghost_tier >= 0 and p.power_ticks > 0):
				if p.power_ticks > 0:
					var pts := r.score_ghost_base << mini(p.ghost_chain, 3)
					award(p, pts)
					p.ghost_chain += 1
					p.ghosts_eaten += 1
					g.mode = GhostState.MODE_EATEN
					g.mode_ticks = 0 if level.has_house() else r.ghost_respawn_ticks
					g.want = Dir.NONE
					_events.append(SimEvent.new(SimEvent.Type.GHOST_EATEN, p.id, g.id, pts))
			elif p.shield_ticks == 0 and p.power_ticks == 0:
				_kill(p)
				_events.append(SimEvent.new(SimEvent.Type.PAC_DIED, p.id, g.id))
				break


func _collide_pacs() -> void:
	var r := config.ruleset
	var n := state.pacs.size()
	for i in n:
		var a := state.pacs[i]
		for j in range(i + 1, n):
			var b := state.pacs[j]
			if not a.alive or not b.alive or not _near(a, b) or not touched(i, j):
				continue
			var hunter: PacState = null
			var victim: PacState = null
			if a.power_ticks > 0 and b.power_ticks == 0 and b.shield_ticks == 0:
				hunter = a; victim = b
			elif b.power_ticks > 0 and a.power_ticks == 0 and a.shield_ticks == 0:
				hunter = b; victim = a
			if hunter != null:
				var pts := r.score_rival + victim.streak / r.rival_streak_div
				award(hunter, pts)
				hunter.rivals_eaten += 1
				_kill(victim)
				_events.append(SimEvent.new(SimEvent.Type.PAC_EATEN_BY_PAC, hunter.id, victim.id, pts))


func _kill(p: PacState) -> void:
	p.alive = false
	p.deaths += 1
	p.streak = 0
	p.respawn_ticks = config.ruleset.pac_respawn_ticks
	p.power_ticks = 0
	p.ghost_chain = 0
	p.want = Dir.NONE
	p.want_ttl = 0
	mode.on_pac_killed(self, p)
