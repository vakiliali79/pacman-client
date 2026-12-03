class_name SimpleBot
extends Controller
## Phase 0 bot: go to the nearest item while avoiding tiles near dangerous
## ghosts. Decides only at tile centres. Real utility AI arrives in Phase 4.

const DANGER_RADIUS := 2

var _last_decision_tile: int = -1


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
	var blocked := PackedByteArray()
	blocked.resize(lvl.width * lvl.height)
	if p.power_ticks == 0:
		for g in sim.state.ghosts:
			if g.mode != GhostState.MODE_ACTIVE:
				continue
			for dy in range(-DANGER_RADIUS, DANGER_RADIUS + 1):
				for dx in range(-DANGER_RADIUS, DANGER_RADIUS + 1):
					if absi(dx) + absi(dy) <= DANGER_RADIUS:
						blocked[lvl.idx(g.tx + dx, g.ty + dy)] = 1
	blocked[start] = 0
	var d := GridBfs.first_step_to(lvl, start, sim.state.items, blocked)
	if d == Dir.NONE:
		# Nothing safe: any open direction that is not straight into a ghost.
		for o in Dir.ORDER:
			if lvl.is_open(cx + Dir.DX[o], cy + Dir.DY[o]):
				return o
	return d
