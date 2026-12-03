class_name SimpleBot
extends Controller
## Phase 0 bot: go to the nearest item while avoiding tiles near dangerous
## ghosts. Decides only at tile centres. Real utility AI arrives in Phase 4.
##
## Skill knobs (offline difficulty). The defaults reproduce the Phase 0/1
## behaviour exactly; the bot's own RNG never touches the simulation's.

var danger_radius := 2
## Percent chance, per decision, to pick a random open direction instead.
var mistake_pct := 0
## Hunt frightened ghosts / weaker rivals when powered.
var hunts := false

var _last_decision_tile: int = -1
var _rng := DetRng.new()


static func with_skill(difficulty: int, seed_value: int) -> SimpleBot:
	var b := SimpleBot.new()
	b._rng.reseed(seed_value)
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


func decide(sim: Simulation, slot: int) -> int:
	var p := sim.state.pacs[slot]
	if not p.alive:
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
	if start == _last_decision_tile and p.dir != Dir.NONE:
		return Dir.NONE
	_last_decision_tile = start
	if mistake_pct > 0 and _rng.range_n(100) < mistake_pct:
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
	if p.power_ticks == 0:
		for g in sim.state.ghosts:
			if g.mode != GhostState.MODE_ACTIVE:
				continue
			for dy in range(-danger_radius, danger_radius + 1):
				for dx in range(-danger_radius, danger_radius + 1):
					if absi(dx) + absi(dy) <= danger_radius:
						blocked[lvl.idx(g.tx + dx, g.ty + dy)] = 1
	elif hunts and p.power_ticks > 45:
		var prey := PackedByteArray()
		prey.resize(lvl.width * lvl.height)
		var any := false
		for g in sim.state.ghosts:
			if g.mode == GhostState.MODE_FRIGHTENED:
				prey[lvl.idx(g.tx, g.ty)] = 1
				any = true
		if any:
			goal = prey
			hunting = true
	blocked[start] = 0
	var d := GridBfs.first_step_to(lvl, start, goal, blocked)
	if d == Dir.NONE and hunting:
		d = GridBfs.first_step_to(lvl, start, sim.state.items, blocked)
	if d == Dir.NONE:
		# Nothing safe: any open direction that is not straight into a ghost.
		for o in Dir.ORDER:
			if lvl.is_open(cx + Dir.DX[o], cy + Dir.DY[o]):
				return o
	return d
