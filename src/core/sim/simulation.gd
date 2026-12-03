class_name Simulation
extends RefCounted
## Deterministic, headless game simulation. Used unchanged by the offline
## client, the authoritative Arena Server and the replay verifier.
##
## Determinism rules: integers only, DetRng only, fixed iteration order,
## no engine time / OS / Node access.

const HZ := 30

var config: MatchConfig
var level: LevelData
var state: SimState
var mode: GameMode
var _events: Array[SimEvent] = []


func _init(cfg: MatchConfig, lvl: LevelData) -> void:
	config = cfg
	level = lvl
	mode = Modes.create(cfg.mode)
	state = SimState.new()
	state.rng.reseed(cfg.seed)
	state.items = lvl.items.duplicate()
	state.items_left = 0
	for v in state.items:
		if v != LevelData.ITEM_NONE:
			state.items_left += 1
	assert(cfg.player_count <= lvl.pac_spawns.size(), "not enough spawns")
	for i in cfg.player_count:
		var p := PacState.new()
		p.id = i
		p.spawn_tile = lvl.pac_spawns[i]
		Movement.place_at(p, lvl, p.spawn_tile)
		state.pacs.append(p)
	for i in cfg.ghost_count:
		var g := GhostState.new()
		g.id = i
		g.spawn_tile = lvl.ghost_spawns[i % lvl.ghost_spawns.size()]
		Movement.place_at(g, lvl, g.spawn_tile)
		state.ghosts.append(g)
	mode.on_setup(self)


func restore(bytes: PackedByteArray) -> void:
	state = SimState.deserialize(bytes)


## Advances one tick. Tick order is part of the rules (see docs/01 §4.2).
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
	# 3+4. movement (ghost decisions happen at tile centres inside the loop)
	for p in state.pacs:
		p.prev_tile = Movement.nearest_tile(p, level)
		if not p.alive:
			continue
		Movement.apply_reversal(p, level)
		var left := r.pac_speed
		while left > 0:
			var before := left
			left = Movement.advance(p, level, left)
			if left == before:
				break
	for g in state.ghosts:
		g.prev_tile = Movement.nearest_tile(g, level)
		if g.mode == GhostState.MODE_RESPAWNING:
			continue
		if g.force_reverse and g.prog > 0 and g.dir != Dir.NONE:
			g.want = Dir.opposite(g.dir)
			Movement.apply_reversal(g, level)
		g.force_reverse = false
		var left := r.ghost_fright_speed if g.mode == GhostState.MODE_FRIGHTENED else r.ghost_speed
		while left > 0:
			if g.prog == 0:
				g.dir = GhostBrain.choose_dir(self, g)
			var before := left
			left = Movement.advance(g, level, left)
			if left == before:
				break
	# 5. pickups (start slot rotates each tick so no slot is always first)
	var n := state.pacs.size()
	for k in n:
		var p := state.pacs[(k + state.tick) % n]
		if p.alive:
			_pickup(p)
	# 6. collisions
	_collide_ghosts()
	_collide_pacs()
	# 7. end check
	var reason := mode.check_end(self)
	if reason != GameMode.END_NONE:
		state.ended = true
		state.end_reason = reason
		_events.append(SimEvent.new(SimEvent.Type.MATCH_ENDED, reason))
	state.tick += 1
	return _events


func _tick_timers() -> void:
	var r := config.ruleset
	for p in state.pacs:
		if p.power_ticks > 0:
			p.power_ticks -= 1
			if p.power_ticks == 0:
				p.ghost_chain = 0
		if p.shield_ticks > 0:
			p.shield_ticks -= 1
		if not p.alive and p.respawn_ticks > 0:
			p.respawn_ticks -= 1
			if p.respawn_ticks == 0 and mode.can_respawn(self, p):
				p.alive = true
				p.shield_ticks = r.spawn_shield_ticks
				Movement.place_at(p, level, p.spawn_tile)
				_events.append(SimEvent.new(SimEvent.Type.PAC_RESPAWNED, p.id))
	for g in state.ghosts:
		if g.mode_ticks > 0:
			g.mode_ticks -= 1
			if g.mode_ticks == 0:
				if g.mode == GhostState.MODE_RESPAWNING:
					Movement.place_at(g, level, g.spawn_tile)
					_events.append(SimEvent.new(SimEvent.Type.GHOST_RESPAWNED, g.id))
				g.mode = GhostState.MODE_CHASE


func _pickup(p: PacState) -> void:
	var r := config.ruleset
	var t := Movement.nearest_tile(p, level)
	var item := state.items[t]
	if item == LevelData.ITEM_NONE:
		return
	state.items[t] = LevelData.ITEM_NONE
	state.items_left -= 1
	if item == LevelData.ITEM_PELLET:
		p.score += r.score_pellet
		p.pellets_eaten += 1
		_events.append(SimEvent.new(SimEvent.Type.PELLET_EATEN, p.id, t))
	else:
		p.score += r.score_power
		p.power_ticks = r.fright_ticks
		p.ghost_chain = 0
		for g in state.ghosts:
			if g.mode != GhostState.MODE_RESPAWNING:
				g.mode = GhostState.MODE_FRIGHTENED
				g.mode_ticks = r.fright_ticks
				g.force_reverse = true
		_events.append(SimEvent.new(SimEvent.Type.POWER_EATEN, p.id, t))


static func _touching(a: ActorState, b: ActorState, lvl: LevelData) -> bool:
	var ta := Movement.nearest_tile(a, lvl)
	var tb := Movement.nearest_tile(b, lvl)
	return ta == tb or (ta == b.prev_tile and tb == a.prev_tile)


func _collide_ghosts() -> void:
	var r := config.ruleset
	for p in state.pacs:
		if not p.alive:
			continue
		for g in state.ghosts:
			if g.mode == GhostState.MODE_RESPAWNING or not _touching(p, g, level):
				continue
			if g.mode == GhostState.MODE_FRIGHTENED:
				if p.power_ticks > 0:
					var pts := r.score_ghost_base << mini(p.ghost_chain, 3)
					p.score += pts
					p.ghost_chain += 1
					p.ghosts_eaten += 1
					g.mode = GhostState.MODE_RESPAWNING
					g.mode_ticks = r.ghost_respawn_ticks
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
			if not a.alive or not b.alive or not _touching(a, b, level):
				continue
			var hunter: PacState = null
			var victim: PacState = null
			if a.power_ticks > 0 and b.power_ticks == 0 and b.shield_ticks == 0:
				hunter = a; victim = b
			elif b.power_ticks > 0 and a.power_ticks == 0 and a.shield_ticks == 0:
				hunter = b; victim = a
			if hunter != null:
				hunter.score += r.score_rival
				hunter.rivals_eaten += 1
				_kill(victim)
				_events.append(SimEvent.new(SimEvent.Type.PAC_EATEN_BY_PAC, hunter.id, victim.id))


func _kill(p: PacState) -> void:
	p.alive = false
	p.deaths += 1
	p.respawn_ticks = config.ruleset.pac_respawn_ticks
	p.power_ticks = 0
	p.want = Dir.NONE
	mode.on_pac_killed(self, p)
